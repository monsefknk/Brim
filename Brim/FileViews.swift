import BrimKit
import SwiftUI

/// AirDrop. Received: rings close in, the file drops out of the notch and lands in the middle of them.
/// Sent: the file shoots up into the notch, and a tick stays behind.
struct AirDropView: View {
    static let impact = 0.62
    var h: Happening
    var files: FileBatch
    var sent: Bool
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            ZStack {
                rings(hit)
                if sent { sending(hit) } else { receiving(hit) }
            }
            .frame(width: 78, height: 78)
        }
    }

    private func receiving(_ hit: Double) -> some View {
        let fall = Motion.ramp(t, from: 0.1, over: Self.impact - 0.1)
        let away = calm ? 0 : 1 - fall * fall
        let live = !calm && hit > 0
        let bounce = live ? sin(hit * 17) * exp(-hit * 6) : 0
        return ZStack {
            FileCard(files: files)
                .overlay(alignment: .bottomTrailing) { Tick(size: 19).scaleEffect(calm ? 1 : max(0.01, Motion.spring(hit - 0.35, response: 0.4, damping: 0.5))).offset(x: 7, y: 6).opacity(hit > 0.35 || calm ? 1 : 0) }
                .scaleEffect(x: 1 + 0.16 * bounce, y: 1 - 0.16 * bounce, anchor: .bottom)
                .rotationEffect(.degrees(-24 * away))
                .offset(y: -135 * away)
            if live { Sparks(q: Motion.ramp(hit, from: 0, over: 0.45), count: 11, from: 28, to: 62) }
        }
    }

    private func sending(_ hit: Double) -> some View {
        let up = calm ? 1 : Motion.ramp(hit, from: 0, over: 0.34)
        // It ducks before it jumps.
        let duck = calm ? 0 : sin(.pi * Motion.ramp(t, from: 0.36, over: Self.impact - 0.36 + 0.05))
        return ZStack {
            VStack(spacing: 0) {
                FileCard(files: files)
                HStack(alignment: .top, spacing: 8) {
                    ForEach([18.0, 34, 22], id: \.self) { Capsule().fill(.white.opacity(0.45)).frame(width: 2.5, height: $0) }
                }
                .padding(.top, 5)
                .frame(height: 0, alignment: .top)
                .opacity(up > 0 ? 1 : 0)
            }
            .scaleEffect(x: 1 + 0.1 * duck, y: 1 - 0.14 * duck, anchor: .bottom)
            .scaleEffect(calm ? 1 : max(0.01, Motion.spring(t - 0.06, response: 0.4, damping: 0.62)) * (1 - 0.35 * up))
            .offset(y: 5 * duck - 170 * up * up)
            .opacity(calm ? 0 : 1)
            Tick(size: 40).scaleEffect(calm ? 1 : max(0.01, Motion.spring(hit - 0.26, response: 0.45, damping: 0.52))).opacity(hit > 0.26 || calm ? 1 : 0)
            if !calm { Sparks(q: Motion.ramp(hit, from: 0.3, over: 0.45), count: 11, from: 26, to: 60) }
        }
    }

    /// AirDrop's rings, open at the bottom. They close in on what's coming, or spread from what left.
    private func rings(_ hit: Double) -> some View {
        ForEach(0..<3, id: \.self) { i in
            let settled = calm ? 1 : Motion.ramp(hit, from: 0, over: 0.35)
            let phase = (t * 1.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let searching = (sent ? 26 + 50 * phase : 76 - 50 * phase)
            let rest = 33 + 9.5 * Double(i)
            let radius = searching + (rest - searching) * Motion.easeOut(settled)
            // At rest a glimmer runs through them, the way the signal goes.
            let glimmer = calm ? 0 : 0.22 * max(0, sin((sent ? t * 5 - Double(i) * 0.9 : t * 5 + Double(i) * 0.9)))
            let quiet = 0.62 - 0.17 * Double(i) + glimmer
            let opacity = (1 - settled) * 0.7 * sin(.pi * phase) + settled * quiet
            Circle().trim(from: 0.1, to: 0.9)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(90))
                .frame(width: radius * 2, height: radius * 2)
                .opacity(opacity * Motion.ramp(t, from: 0.08, over: 0.2))
        }
        .frame(width: 0, height: 0)
    }
}

/// A download is done: the file drops into a tray.
struct DownloadView: View {
    static let impact = 0.6
    var h: Happening
    var files: FileBatch
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let fall = Motion.ramp(t, from: 0.14, over: Self.impact - 0.14)
        let away = calm ? 0 : 1 - fall * fall
        let live = !calm && hit > 0
        let dip = live ? 8 * sin(hit * 15) * exp(-hit * 5.5) : 0
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.accent.opacity(0.38))
                    .frame(width: 78, height: 30).offset(y: 18 + dip)
                FileCard(files: files)
                    .rotationEffect(.degrees(16 * away))
                    .offset(y: -1 - 135 * away + dip * 0.4 - (live ? 9 * abs(sin(hit * 8)) * exp(-hit * 6) : 0))
                TrayFront()
                    .fill(LinearGradient(colors: [Palette.accent, Palette.accent.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                    .background(TrayFront().fill(.black))
                    .frame(width: 86, height: 27).offset(y: 25 + dip)
                Tick(size: 20).scaleEffect(calm ? 1 : max(0.01, Motion.spring(hit - 0.35, response: 0.4, damping: 0.5)))
                    .opacity(hit > 0.35 || calm ? 1 : 0).offset(x: 20, y: -20)
                if live { Sparks(q: Motion.ramp(hit, from: 0, over: 0.45), count: 11, from: 34, to: 72, squash: 0.7).offset(y: 12) }
            }
            .scaleEffect(calm ? 1 : 0.7 + 0.3 * Motion.spring(t - 0.02, response: 0.42, damping: 0.65))
            .opacity(Motion.ramp(t, from: 0.04, over: 0.15))
            .frame(width: 86, height: 78)
        }
    }
}

/// The front of an in-tray, with a dip to reach in by.
private struct TrayFront: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let dip = r.height * 0.34, corner = r.height * 0.42
        p.move(to: CGPoint(x: r.minX, y: r.minY + 4))
        p.addQuadCurve(to: CGPoint(x: r.minX + 4, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + 20, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 30, y: r.minY + dip), control: CGPoint(x: r.minX + 25, y: r.minY + dip))
        p.addLine(to: CGPoint(x: r.maxX - 30, y: r.minY + dip))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 20, y: r.minY), control: CGPoint(x: r.maxX - 25, y: r.minY + dip))
        p.addLine(to: CGPoint(x: r.maxX - 4, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + 4), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - corner))
        p.addQuadCurve(to: CGPoint(x: r.maxX - corner, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + corner, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - corner), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// A page with a turned corner and the kind of file on it; a small pile for several.
private struct FileCard: View {
    var files: FileBatch
    var body: some View {
        ZStack {
            if files.count > 2 { page(0.72).rotationEffect(.degrees(-13), anchor: .bottom).offset(x: -4) }
            if files.count > 1 { page(0.84).rotationEffect(.degrees(12), anchor: .bottom).offset(x: 4) }
            page(0.97)
            Image(systemName: files.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(white: 0.24)).offset(y: 3)
        }
        .frame(width: 35, height: 43)
    }

    private func page(_ white: Double) -> some View {
        ZStack(alignment: .topTrailing) {
            Page().fill(Color(white: white))
            Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 0, y: 10)); p.addLine(to: CGPoint(x: 10, y: 10)); p.closeSubpath() }
                .fill(Color(white: white - 0.25)).frame(width: 10, height: 10)
        }
        .frame(width: 35, height: 43)
    }

    private struct Page: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            let c: CGFloat = 6, fold: CGFloat = 10
            p.move(to: CGPoint(x: r.minX + c, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - fold, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + fold))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            return p
        }
    }
}

/// Done.
private struct Tick: View {
    var size: CGFloat
    var body: some View {
        Circle().fill(Palette.accent)
            .overlay { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(Palette.onAccent) }
            .padding(size * 0.09)
            .background(Circle().fill(.black))
            .frame(width: size * 1.18, height: size * 1.18)
    }
}
