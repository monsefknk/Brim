import AppKit
import BrimKit
import SwiftUI
import UniformTypeIdentifiers

/// Layout numbers, in the window's SwiftUI coordinates (origin top-left).
struct NotchLayout {
    var window: CGSize
    var notch: CGSize          // the hardware notch (or pill)
    var notchCenterX: CGFloat  // relative to the window

    func rect(expansion e: CGFloat, wings: Bool) -> CGRect {
        let closedW = notch.width + (wings ? 2 * NotchGeometry.wingWidth : 0) + 2 * flare(0)
        let closed = CGRect(x: notchCenterX - closedW / 2, y: 0, width: closedW, height: notch.height)
        let open = CGRect(x: notchCenterX - window.width / 2, y: 0, width: window.width, height: window.height)
        return CGRect(x: closed.minX + (open.minX - closed.minX) * e, y: 0,
                      width: closed.width + (open.width - closed.width) * e,
                      height: closed.height + (open.height - closed.height) * e)
    }
    func flare(_ e: CGFloat) -> CGFloat { 6 + 8 * e }
    func corner(_ e: CGFloat) -> CGFloat { 10 + 14 * e }
}

struct NotchShape: Shape {
    var flare: CGFloat
    var corner: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, corner) }
        set { flare = newValue.first; corner = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines(NotchOutline(rect: rect, flare: flare, corner: corner).edge())
        p.closeSubpath()       // closes along the top edge of the screen
        return p
    }
}

struct NotchView: View {
    @Bindable var model: BrimModel
    var layout: NotchLayout
    /// For snapshots: a fixed expansion instead of the animated open/closed state.
    var fixedExpansion: CGFloat?

    private var e: CGFloat { fixedExpansion ?? (model.isOpen ? 1 : 0) }
    private var showWings: Bool { model.peek != nil }

    var body: some View {
        let r = layout.rect(expansion: e, wings: showWings)
        let flare = layout.flare(e), corner = layout.corner(e)
        ZStack(alignment: .topLeading) {
            NotchShape(flare: flare, corner: corner)
                .fill(.black)
                .shadow(color: .black.opacity(0.5 * e), radius: 14, y: 6)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX)
            if model.timer.isRunning || !model.timer.isIdle {
                ProgressTrace(rect: r, flare: flare, corner: corner, fraction: model.timer.progress(at: model.now))
                    .stroke(model.timer.phase == .focus ? Color.accentColor : .orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .opacity(model.timer.isRunning ? 1 : 0.5)
            }
            if e < 0.5, let peek = model.peek { wings(peek, rect: r).opacity(1 - e * 2) }
            if e > 0.5 {
                expanded
                    .frame(width: r.width - 2 * flare - 36, height: r.height - layout.notch.height - 14, alignment: .top)
                    .offset(x: r.minX + flare + 18, y: layout.notch.height + 4)
                    .opacity((e - 0.5) * 2)
            }
        }
        .frame(width: layout.window.width, height: layout.window.height, alignment: .topLeading)
        .animation(fixedExpansion == nil ? .spring(response: 0.38, dampingFraction: 0.78) : nil, value: model.isOpen)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: showWings)
        .modifier(FileDrop(model: model, enabled: fixedExpansion == nil))
        .environment(\.colorScheme, .dark)
    }

    private func wings(_ peek: Peek, rect r: CGRect) -> some View {
        HStack(spacing: 0) {
            Image(systemName: peek.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(peek.priority == .alert ? Color.accentColor : .white)
                .frame(width: NotchGeometry.wingWidth)
            Spacer(minLength: layout.notch.width)
            Text(peek.text)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: NotchGeometry.wingWidth)
        }
        .frame(width: r.width - 2 * layout.flare(0), height: layout.notch.height)
        .offset(x: r.minX + layout.flare(0))
        .accessibilityElement(children: .combine)
    }

    // MARK: Open

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(BrimModel.Tab.allCases, id: \.self) { tab in
                    Button(tab.rawValue) { model.tab = tab }
                        .buttonStyle(TabStyle(selected: model.tab == tab))
                }
                Spacer()
                if let peek = model.peek, model.tab == .shelf || peek.key != "timer" {
                    Label(peek.text, systemImage: peek.symbol).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            switch model.tab {
            case .focus: FocusPane(model: model)
            case .shelf: ShelfPane(model: model, scrolls: fixedExpansion == nil)
            }
        }
    }
}

/// Accepts files dropped anywhere on the notch. Left out of snapshots (ImageRenderer can't draw drop targets).
struct FileDrop: ViewModifier {
    @Bindable var model: BrimModel
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
                let model = model
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in model.addToShelf([url]) }
                    }
                }
                return true
            }
        } else {
            content
        }
    }
}

struct TabStyle: ButtonStyle {
    var selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(selected ? .white.opacity(0.16) : .clear, in: .capsule)
            .foregroundStyle(selected ? .white : .white.opacity(0.55))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The timer's progress, drawn along the notch's lower edge from left to right.
struct ProgressTrace: Shape {
    var rect: CGRect, flare: CGFloat, corner: CGFloat, fraction: Double
    func path(in _: CGRect) -> Path {
        var p = Path()
        let inset = rect.insetBy(dx: 0, dy: 0)
        let pts = NotchOutline(rect: inset, flare: flare, corner: corner).trace(fraction)
        if pts.count > 1 { p.addLines(pts) }
        return p
    }
}

struct FocusPane: View {
    var model: BrimModel
    var body: some View {
        let t = model.timer, now = model.now
        HStack(spacing: 22) {
            ZStack {
                Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                Circle().trim(from: 0, to: t.progress(at: now))
                    .stroke(t.phase == .focus ? Color.accentColor : .orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(FocusTimer.clock(t.remaining(at: now)))
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .frame(width: 104, height: 104)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(t.phase.title), \(FocusTimer.clock(t.remaining(at: now))) left")

            VStack(alignment: .leading, spacing: 10) {
                Text(t.phase.title).font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(i < t.completedFocus % 4 ? Color.accentColor : .white.opacity(0.15)).frame(width: 8, height: 8)
                    }
                    Text(t.completedFocus == 1 ? "1 session done" : "\(t.completedFocus) sessions done").font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
                }
                HStack(spacing: 8) {
                    Button(t.isRunning ? "Pause" : (t.isIdle ? "Start" : "Resume"), systemImage: t.isRunning ? "pause.fill" : "play.fill") { model.toggleTimer() }
                        .buttonStyle(.borderedProminent)
                    Button("Skip", systemImage: "forward.end.fill") { model.skip() }
                    Button("Reset", systemImage: "arrow.counterclockwise") { model.reset() }.disabled(t.isIdle)
                }
                .controlSize(.regular)
                Text("The line under the notch fills as the session runs.").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct ShelfPane: View {
    var model: BrimModel
    var scrolls = true
    var body: some View {
        if model.shelf.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 30)).foregroundStyle(model.dropTargeted ? Color.accentColor : .secondary)
                Text("Drop files on the notch to keep them here").font(.callout.weight(.medium))
                Text("Drag them out again into any app or folder.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.white.opacity(model.dropTargeted ? 0.5 : 0.18)))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                let tiles = HStack(spacing: 12) {
                    ForEach(model.shelf.items) { item in ShelfTile(item: item) { model.shelf.remove(item.path) } }
                }
                if scrolls { ScrollView(.horizontal, showsIndicators: false) { tiles } } else { tiles.frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Text(model.shelf.summary).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { model.shelf.removeAll() }.buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ShelfTile: View {
    var item: Shelf.Item
    var remove: () -> Void
    @State private var hovering = false
    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 52, height: 52)
            Text(item.name).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle).frame(width: 84)
        }
        .padding(6)
        .background(.white.opacity(hovering ? 0.1 : 0), in: .rect(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.8)) }
                    .buttonStyle(.plain).accessibilityLabel("Remove \(item.name)")
            }
        }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: item.path)) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
            Divider()
            Button("Remove from Shelf", action: remove)
        }
        .help(item.path)
    }
}

