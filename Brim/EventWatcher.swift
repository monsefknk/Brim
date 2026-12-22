import AppKit
import BrimKit
import DiskArbitration

/// Drives being plugged in, files arriving in Downloads, and the Mac being locked and unlocked.
/// macOS announces all of it, so nothing is polled.
@MainActor
final class EventWatcher {
    private let model: BrimModel
    private var lockedAt: Date?
    /// Debug only: lets a disk image stand in for a drive.
    private let imagesCount = ProcessInfo.processInfo.environment["BRIM_DISK_IMAGES"] != nil

    /// Debug only: another folder can stand in for Downloads.
    private let downloads = ProcessInfo.processInfo.environment["BRIM_DOWNLOADS"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    private var folder: DispatchSourceFileSystemObject?
    private var found: DownloadsWatch?
    private var isAsking = false, isLooking = false
    private var nextLook: DispatchWorkItem?
    private var changedAt: Date?

    init(model: BrimModel) { self.model = model }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { self?.mounted(url) }
        }
        model.downloadsSwitched = { [weak self] in self?.watchDownloads() }
        watchDownloads()
        // Not in Apple's documentation, but every Mac has sent these two for over a decade.
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked() }
        }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        }
    }

    func locked() {
        lockedAt = lockedAt ?? .now
        model.isLocked = true
    }

    func unlocked() {
        let away = lockedAt.map { Date.now.timeIntervalSince($0) }
        lockedAt = nil
        // Once the desktop has faded in.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.lockedAt == nil else { return }
                if self.model.animates(.unlock) {
                    self.model.show(.happening(Happening(.unlocked(hour: Calendar.current.component(.hour, from: .now), away: away), at: .now)))
                }
                self.model.isLocked = false
            }
        }
    }

    private func mounted(_ url: URL) {
        guard model.animates(.drive) else { return }
        guard let drive = Self.drive(at: url, imagesCount: imagesCount) else { NotchController.log("brim: volume ignored"); return }
        NotchController.log("brim: drive in")
        model.show(.happening(Happening(.drive(drive), at: .now)))
    }

    /// What Disk Arbitration knows about a volume. It never looks at the files on it.
    private static func drive(at url: URL, imagesCount: Bool) -> Drive? {
        var fs = statfs()
        guard statfs(url.path, &fs) == 0, let session = DASessionCreate(nil),
              let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL),
              let info = DADiskCopyDescription(disk) as? [String: Any] else { return nil }
        func value<T>(_ key: CFString) -> T? { info[key as String] as? T }
        let connection: String? = value(kDADiskDescriptionDeviceProtocolKey)
        guard Drive.isWorthShowing(connection: imagesCount ? "USB" : connection,
                                   isInternal: value(kDADiskDescriptionDeviceInternalKey) ?? false,
                                   isNetwork: value(kDADiskDescriptionVolumeNetworkKey) ?? false,
                                   isHidden: fs.f_flags & UInt32(MNT_DONTBROWSE) != 0) else { return nil }
        let block = Int64(fs.f_bsize)
        return Drive(name: value(kDADiskDescriptionVolumeNameKey) ?? url.lastPathComponent,
                     isCard: connection == "Secure Digital",
                     total: Int64(fs.f_blocks) * block, free: Int64(fs.f_bavail) * block)
    }

    // MARK: Downloads

    /// Starts or stops, as Settings says. The first time, macOS asks whether Brim may look there.
    private func watchDownloads() {
        guard let downloads, MomentKind.allCases.contains(where: { $0.needsDownloads && model.animates($0) }) else {
            folder?.cancel()
            folder = nil; found = nil
            model.downloadsBlocked = false
            return
        }
        guard folder == nil, !isAsking else { return }
        isAsking = true
        Task {
            // Not on the main thread: macOS holds this call until its question is answered.
            let present = await Task.detached { Self.look(in: downloads) }.value
            isAsking = false
            let descriptor = present == nil ? -1 : open(downloads.path, O_EVTONLY)
            model.downloadsBlocked = descriptor < 0
            guard let present, descriptor >= 0 else { NotchController.log("brim: downloads blocked"); return }
            found = DownloadsWatch(present: present)
            follow(descriptor)
            watchDownloads()                // it may have been switched off meanwhile
        }
    }

    private func follow(_ descriptor: Int32) {
        NotchController.log("brim: watching downloads")
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.lookSoon(after: 0.6) } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        folder = source
    }

    /// Several files come in one after the other: waits for a pause, but not for ever.
    private func lookSoon(after delay: TimeInterval) {
        let first = changedAt ?? .now
        changedAt = first
        nextLook?.cancel()
        let look = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.lookNow() } }
        nextLook = look
        let patience = max(0, 3 - Date.now.timeIntervalSince(first))
        DispatchQueue.main.asyncAfter(deadline: .now() + min(delay, patience), execute: look)
    }

    private func lookNow() {
        changedAt = nil
        guard let downloads, folder != nil else { return }
        guard !isLooking else { return lookSoon(after: 0.5) }
        isLooking = true
        Task {
            let now = await Task.detached { Self.look(in: downloads) }.value
            isLooking = false
            guard let now, let arrivals = found?.update(now, at: .now) else { return }
            for a in arrivals {
                NotchController.log("brim: \(a.origin == .airDrop ? "airdrop" : "download") in, files: \(a.files.count)")
                if a.origin == .airDrop, model.animates(.airDrop) { model.show(.happening(Happening(.airDrop(a.files, sent: false), at: .now))) }
                if a.origin == .browser, model.animates(.download) { model.show(.happening(Happening(.download(a.files), at: .now))) }
            }
            if found?.isWaiting == true { lookSoon(after: 2) }
        }
    }

    /// Names, sizes and macOS's mark for where each file came from. The files themselves stay shut.
    private nonisolated static func look(in folder: URL) -> [FolderEntry]? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        return names.compactMap { name in
            let path = folder.path + "/" + name
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: 512)
            let length = getxattr(path, "com.apple.quarantine", &bytes, bytes.count, 0, XATTR_NOFOLLOW)
            return FolderEntry(id: info.st_ino, name: name, size: info.st_size, isFolder: info.st_mode & S_IFMT == S_IFDIR,
                               mark: length > 0 ? String(decoding: bytes.prefix(length), as: UTF8.self) : nil)
        }
    }
}
