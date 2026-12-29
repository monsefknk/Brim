import AppKit
import BrimKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Everything inside the open notch: the tabs, and the chosen one's pane below them.
struct OpenNotch: View {
    var model: BrimModel
    /// Off in snapshots, where nothing may move.
    var live = true
    var notchHeight: CGFloat = 32
    @Environment(\.accessibilityReduceMotion) private var calm

    /// The week and what's going on belong beside these; the others get the whole width.
    private var hasColumn: Bool { !model.dropTargeted && [.focus, .next, .tools].contains(model.tab) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 22) {
                ZStack(alignment: .topLeading) {
                    if model.dropTargeted {
                        DropPane(spot: model.dropSpot).transition(.opacity)
                    } else {
                        pane
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .id(model.tab)
                            .transition(turn)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if hasColumn { GlanceColumn(model: model).frame(width: 150).transition(.opacity) }
            }
        }
        // Beside the real notch, where nothing else fits.
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                if let a = model.awake {
                    Image(systemName: "cup.and.saucer.fill").font(.caption).foregroundStyle(Palette.accent)
                        .help(a.label(at: model.now)).accessibilityLabel(a.label(at: model.now))
                }
                if let b = model.battery { BatteryBadge(reading: b) }
            }
            .frame(height: notchHeight)
            .offset(y: -notchHeight - 6)
        }
        .animation(live ? .snappy(duration: 0.28) : nil, value: model.tab)
        .animation(live ? .snappy(duration: 0.2) : nil, value: model.dropTargeted)
    }

    /// The new tab glides in from the side it's on while the old one is already gone.
    private var turn: AnyTransition {
        let gone = AnyTransition.opacity.animation(.easeOut(duration: 0.09))
        let come = calm ? AnyTransition.opacity : .offset(x: model.turnsForward ? 22 : -22).combined(with: .opacity)
        return .asymmetric(insertion: come, removal: gone)
    }

    @ViewBuilder private var pane: some View {
        switch model.tab {
        case .home: HomePane(model: model, live: live)
        case .clipboard: ClipboardPane(model: model, live: live)
        case .player: PlayerPane(model: model, animated: live)
        case .focus: FocusPane(model: model)
        case .shelf: ShelfPane(model: model, live: live)
        case .next: NextUpPane(model: model)
        case .notes: NotesPane(model: model, editable: live)
        case .mirror: MirrorPane(model: model, live: live)
        case .tools: ToolsPane(model: model)
        }
    }
}

// MARK: Tabs

/// Icons, and the chosen one's name beside its own icon.
struct TabBar: View {
    var model: BrimModel
    @Namespace private var pill
    /// Kept here, not in each button: the icons move under a resting pointer, and one that has moved
    /// away isn't told. This way only one is ever lit.
    @State private var hovered: BrimModel.Tab?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(model.tabs.shown, id: \.self) { tab in
                TabButton(tab: tab, selected: model.tab == tab, hovering: hovered == tab, pill: pill) { model.tab = tab }
                    .onHover { inside in
                        if inside { hovered = tab } else if hovered == tab { hovered = nil }
                    }
            }
        }
        .padding(5)
        .frame(height: NotchGeometry.dockHeight)
        .background(.black.opacity(0.9), in: .capsule)
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        .animation(.snappy(duration: 0.28), value: model.tab)
        .onHover { if !$0 { hovered = nil } }
        .onChange(of: model.tab) { hovered = nil }
    }
}

private struct TabButton: View {
    var tab: BrimModel.Tab
    var selected: Bool
    var hovering: Bool
    var pill: Namespace.ID
    var choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 6) {
                Image(systemName: tab.symbol).font(.system(size: 12.5, weight: .semibold)).frame(width: 18)
                    // Faded as a whole: a symbol's own colour could stay lit after its tab was left.
                    .opacity(selected ? 1 : hovering ? 0.8 : 0.45)
                if selected {
                    Text(tab.rawValue).font(.system(size: 11.5, weight: .semibold)).fixedSize().transition(.opacity)
                }
            }
            .padding(.horizontal, selected ? 10 : 6)
            .frame(height: 26)
            .background {
                if selected { Capsule().fill(.white.opacity(0.14)).matchedGeometryEffect(id: "pill", in: pill) }
            }
            .foregroundStyle(.white)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(tab.rawValue)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small round button for what's needed now and then.
struct QuietRoundStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(enabled ? 0.85 : 0.3))
            .frame(width: 30, height: 30)
            .background(.white.opacity(configuration.isPressed ? 0.2 : 0.1), in: .circle)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: Dropping files

/// Where dragged files can go: kept on the Shelf, or straight on with AirDrop.
struct DropPane: View {
    var spot: DropSpot
    var body: some View {
        GeometryReader { g in
            let gap: CGFloat = 12, left = g.size.width * DropSpot.shelfShare - gap / 2
            HStack(spacing: gap) {
                place(.shelf, "tray.and.arrow.down.fill", "Shelf", "Keep it here for now").frame(width: left)
                place(.airDrop, "dot.radiowaves.up.forward", "AirDrop", "Send it right away")
            }
        }
        .padding(.bottom, 4)
    }

    private func place(_ s: DropSpot, _ symbol: String, _ title: String, _ detail: String) -> some View {
        let chosen = s == spot
        return VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 26, weight: .medium))
                .foregroundStyle(chosen ? Palette.accent : .white.opacity(0.5))
                .frame(height: 34)
                .scaleEffect(chosen ? 1.12 : 1)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(chosen ? AnyShapeStyle(Palette.accent.opacity(0.16)) : AnyShapeStyle(.white.opacity(0.05)), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? Palette.accent : .white.opacity(0.08), lineWidth: chosen ? 1.5 : 1))
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: chosen)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Pictures of files

/// Previews of the files on the Shelf, or their icons. Made in the background and kept: asking for
/// one while drawing held the notch up for a tenth of a second.
@MainActor
final class FilePictures {
    static let shared = FilePictures()
    nonisolated static let side: CGFloat = 68
    /// A full Shelf twice over; pictures of files that left it long ago aren't worth the memory.
    private let kept = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 40
        return cache
    }()

    func known(_ path: String) -> NSImage? { kept.object(forKey: path as NSString) }

    func picture(for path: String) async -> NSImage {
        if let known = known(path) { return known }
        // Quick Look works elsewhere: a preview when the file has one, its icon otherwise.
        let made = await Self.look(at: path) ?? Self.usual(path)
        kept.setObject(made, forKey: path as NSString)
        return made
    }

    nonisolated private static func look(at path: String) async -> NSImage? {
        let size = CGSize(width: side, height: side)
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: size, scale: 2, representationTypes: [.icon, .thumbnail])
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }

    /// For pictures of files that don't exist: what macOS draws for that kind of file.
    static func usual(_ path: String) -> NSImage {
        NSWorkspace.shared.icon(for: UTType(filenameExtension: (path as NSString).pathExtension) ?? .data)
    }
}
