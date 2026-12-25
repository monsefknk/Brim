import AppKit
import BrimKit
import SwiftUI

/// Reads what's being dragged: files, the promise of files (Photos, Mail, most browsers), or just a picture.
enum DragContents {
    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) } + [.png, .tiff]

    static func isWelcome(_ board: NSPasteboard) -> Bool { board.availableType(from: types) != nil }

    /// Hands over the files, at once or when their app has written them. `waiting` is called when it will take a while.
    @MainActor
    static func take(from board: NSPasteboard, into root: URL, waiting: () -> Void = {}, done: @escaping @MainActor ([URL]) -> Void) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            done(urls)
            return true
        }
        let folder = root.appending(path: UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return false }
        if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            waiting()
            // Both closures run on the queue below, not on the main thread.
            let batch = PromisedFiles(expected: promises.count) { @Sendable urls in
                NotchController.log("brim: promised files arrived: \(urls.count)")
                if urls.isEmpty { try? FileManager.default.removeItem(at: folder) }
                DispatchQueue.main.async { MainActor.assumeIsolated { done(urls) } }
            }
            let queue = OperationQueue()
            queue.qualityOfService = .userInitiated
            for (i, p) in promises.enumerated() {
                p.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { @Sendable url, error in batch.add(error == nil ? url : nil, at: i) }
            }
            return true
        }
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            let file = folder.appending(path: "Picture.png")
            if (try? data.write(to: file)) != nil { done([file]); return true }
        }
        try? FileManager.default.removeItem(at: folder)
        return false
    }
}

/// Collects promised files, which arrive one by one on a queue of their own, in the order they were dragged.
private final class PromisedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var left: Int
    private var found: [Int: URL] = [:]
    private let done: @Sendable ([URL]) -> Void
    init(expected: Int, done: @escaping @Sendable ([URL]) -> Void) { left = expected; self.done = done }

    func add(_ url: URL?, at i: Int) {
        let all: [URL]? = lock.withLock {
            guard left > 0 else { return nil }
            left -= 1
            found[i] = url
            return left == 0 ? found.sorted { $0.key < $1.key }.map(\.value) : nil
        }
        if let all { done(all) }
    }
}

/// The notch's content, which also takes files: anywhere on it, for the spot they're over.
final class NotchHost: NSHostingView<NotchView> {
    weak var model: BrimModel?
    /// The open notch, from its left edge to its right one.
    var span: ClosedRange<CGFloat> = 0...1

    required init(rootView: NotchView) {
        super.init(rootView: rootView)
        registerForDraggedTypes(DragContents.types)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func spot(_ sender: NSDraggingInfo) -> DropSpot { DropSpot.at(convert(sender.draggingLocation, from: nil).x, in: span) }

    private func takes(_ sender: NSDraggingInfo) -> Bool {
        // Something on its way out of the Shelf isn't coming in.
        guard let model, model.isOpen, model.tabs.shows(.shelf), sender.draggingSource == nil else { return false }
        return DragContents.isWelcome(sender.draggingPasteboard)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takes(sender) else { return [] }
        model?.dropSpot = spot(sender)
        model?.dropTargeted = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let model, model.dropTargeted else { return draggingEntered(sender) }
        let s = spot(sender)
        if s != model.dropSpot { model.dropSpot = s; Haptics.tap(model, .alignment) }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { model?.dropTargeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { model?.dropTargeted = false }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { takes(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let model, takes(sender) else { return false }
        let s = spot(sender)
        model.dropTargeted = false
        return model.take(sender.draggingPasteboard, for: s)
    }
}

extension BrimModel {
    /// Where copies are kept of what came without a file. Demo models use a folder that's thrown away.
    static let ownCopies = URL.applicationSupportDirectory.appending(path: "Brim/Dropped").resolvingSymlinksInPath()
    static let demoCopies = FileManager.default.temporaryDirectory.appending(path: "brim-demo-drops").resolvingSymlinksInPath()
    var copies: URL { defaults == nil ? Self.demoCopies : Self.ownCopies }

    func take(_ board: NSPasteboard, for spot: DropSpot) -> Bool {
        DragContents.take(from: board, into: copies, waiting: { note("Waiting for the file…") }) { [weak self] urls in
            guard let self else { return }
            if urls.isEmpty { note("That file didn't arrive") } else { note(nil); drop(urls, on: spot) }
        }
    }

    /// Copies that have left the Shelf go to the Trash, as a picture from a web page may be the only one there is.
    /// `OwnCopies` makes sure nothing else is ever touched.
    func discardCopies(before: [String], after: [String], toTrash: Bool = true) {
        for folder in OwnCopies.unneeded(before: before, after: after, root: copies.path) {
            if toTrash, defaults != nil, !Self.binContents(of: folder) { continue }
            try? FileManager.default.removeItem(atPath: folder)
        }
    }

    /// False if something couldn't be moved to the Trash; then it stays where it is.
    @discardableResult static func binContents(of folder: String, moved: (URL) -> Void = { _ in }) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
        for file in files {
            var place: NSURL?
            guard (try? FileManager.default.trashItem(at: file, resultingItemURL: &place)) != nil else { return false }
            if let place { moved(place as URL) }
        }
        return true
    }

    /// At launch: copies that were only sent on with AirDrop, or left by a crash.
    func discardOldCopies() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: copies.path)) ?? []
        discardCopies(before: names.map { copies.path + "/" + $0 + "/file" }, after: shelf.items.map(\.path), toTrash: false)
    }
}
