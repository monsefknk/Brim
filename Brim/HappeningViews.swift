import BrimKit
import SwiftUI

/// A session is over: the ring closes, and the bell inside it swings.
struct TimerDoneView: View {
    static let impact = 0.6
    var h: Happening
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let run = Motion.ramp(t, from: 0.1, over: Self.impact - 0.1)
        let live = !calm && hit > 0
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            ZStack {
                Circle().stroke(.white.opacity(0.13), lineWidth: 5).opacity(Motion.ramp(t, from: 0.05, over: 0.2))
                Circle().trim(from: 0, to: calm ? 1 : run * run)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "bell.fill").font(.system(size: 29, weight: .medium))
                    .rotationEffect(.degrees(live ? 24 * sin(hit * 15) * exp(-hit * 1.15) : 0), anchor: .top)
                    .scaleEffect(calm ? 1 : max(0.01, Motion.spring(t - 0.12, response: 0.45, damping: 0.6)))
                if live {
                    waves(hit)
                    waves(hit).scaleEffect(x: -1)
                    Sparks(q: Motion.ramp(hit, from: 0, over: 0.5), count: 12, from: 36, to: 66)
                }
            }
            .frame(width: 68, height: 68)
            .scaleEffect(live ? 1 + 0.13 * sin(hit * 17) * exp(-hit * 6) : 1)
        }
    }

    /// The sound, on one side.
    private func waves(_ hit: Double) -> some View {
        ForEach(0..<3, id: \.self) { i in
            let size = 92 + CGFloat(i) * 20
            Circle().trim(from: 0, to: 0.13)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-23.4))
                .opacity(max(0, sin(hit * 7.5 - Double(i) * 0.8)) * exp(-hit * 0.75) * 0.8)
        }
        .frame(width: 0, height: 0)
    }
}

/// Running low: the battery drains to what's left, turns peach and shakes.
struct BatteryLowView: View {
    static let impact = 1.3
    var h: Happening
    var reading: BatteryReading
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let x = Motion.ramp(t, from: 0.3, over: Self.impact - 0.3)
        let left = Double(reading.percent) / 100
        let level = calm ? left : 1 - (1 - left) * x * x * (3 - 2 * x)
        let low = level <= 0.21
        let shake = calm || hit < 0 ? 0 : sin(hit * 36) * exp(-hit * 4.2) * 9
        // Then it breathes, so it still looks alive.
        let breath = calm || hit < 0.8 ? 0 : 0.03 * sin((hit - 0.8) * 5)
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, tint: low ? Palette.peach : Palette.accent, impact: Self.impact) {
            BatteryPicture(level: level, swell: calm ? 0 : 1.2 + 3.5 * sin(.pi * x) + 4 * exp(-max(0, hit) * 2) * (hit > 0 ? 1 : 0), phase: t * 6,
                           tint: low ? Palette.peach : Palette.accent, onTint: low ? Color(white: 0.08) : Palette.onAccent)
                .scaleEffect((calm ? 1 : 0.6 + 0.4 * Motion.spring(t - 0.05, response: 0.45, damping: 0.7)) + breath)
                .opacity(Motion.ramp(t, from: 0.05, over: 0.2))
                .offset(x: 4 + shake, y: -4)
        }
    }
}

/// Done charging: the battery fills to the top and splashes over.
struct BatteryFullView: View {
    static let impact = 1.15
    var h: Happening
    var reading: BatteryReading
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let x = Motion.ramp(t, from: 0.2, over: Self.impact - 0.2)
        let end = Double(reading.percent) / 100, start = max(0, end - 0.45)
        let live = !calm && hit > 0
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            ZStack {
                if live { splash(hit) }
                BatteryPicture(level: calm ? end : start + (end - start) * x * x, swell: calm ? 0 : 1.2 + 4.8 * x * exp(-max(0, hit) * 1.6), phase: t * 7,
                               bolt: calm ? 1 : Motion.spring(hit, response: 0.42, damping: 0.45), nubFull: end >= 1 && (calm || hit > 0))
                    .overlay { if live { shine(hit) } }
                    .scaleEffect(calm ? 1 : 0.6 + 0.4 * Motion.spring(t - 0.05, response: 0.45, damping: 0.7) + (live ? 0.17 * sin(hit * 15) * exp(-hit * 5.5) : 0))
                    .opacity(Motion.ramp(t, from: 0.05, over: 0.2))
                    .offset(x: 4)
                if live { Sparks(q: Motion.ramp(hit, from: 0, over: 0.5), count: 16, from: 44, to: 92, squash: 0.62) }
            }
            .offset(y: -4)
        }
    }

    /// Drops thrown up and pulled down again.
    private func splash(_ hit: Double) -> some View {
        ForEach(0..<18, id: \.self) { i in
            let spread = Double(i) / 17 * 2 - 1                                // left to right
            let kick = 0.72 + 0.28 * sin(Double(i) * 2.4)                      // not all the same
            Circle().fill(i % 3 == 0 ? .white : Palette.accent)
                .frame(width: 4 + 3 * kick, height: 4 + 3 * kick)
                .offset(x: spread * (52 + 95 * hit), y: -18 - 150 * kick * hit + 260 * hit * hit)
        }
        .frame(width: 0, height: 0)
        .opacity(hit < 1.1 ? 1 - pow(hit / 1.1, 3) : 0)
    }

    /// A band of light across it.
    private func shine(_ hit: Double) -> some View {
        let q = Motion.ramp(hit, from: 0.35, over: 0.7)
        return LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: 34, height: 90).rotationEffect(.degrees(18)).offset(x: -90 + 180 * q)
            .frame(width: 116, height: 52).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .offset(x: -4)
            .opacity(q > 0 && q < 1 ? 1 : 0)
            .allowsHitTesting(false)
    }
}

/// A meeting is close: a calendar drops in and flips to the time it starts, and a ring counts down.
struct MeetingView: View {
    static let impact = 0.45
    var h: Happening
    var start: Date
    var t: Double
    var calm = false

    var body: some View {
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            HStack(spacing: 30) {
                page
                    .offset(y: calm ? 0 : -110 * (1 - Motion.spring(t - 0.08, response: 0.5, damping: 0.6)))
                    .rotationEffect(.degrees(calm ? 0 : 14 * (1 - Motion.spring(t - 0.15, response: 0.5, damping: 0.45))))
                countdown
                    .scaleEffect(calm ? 1 : max(0.01, Motion.spring(t - 0.4, response: 0.5, damping: 0.62)))
                    .opacity(Motion.ramp(t, from: 0.4, over: 0.15))
            }
            .offset(y: -2)
        }
    }

    private var page: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(white: 0.96))
            Text(start, format: .dateTime.hour().minute())
                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5).lineLimit(1).padding(.horizontal, 5)
                .frame(width: 60, height: 44).offset(y: 16)
            // Three leaves go over the top, one after the other.
            ForEach([2, 1, 0], id: \.self) { i in
                let f = calm ? 1 : Motion.easeOut(Motion.ramp(t, from: 0.55 + Double(i) * 0.17, over: 0.42))
                leaf(i).frame(width: 60, height: 44)
                    .rotation3DEffect(.degrees(168 * f), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.45)
                    .opacity(1 - Motion.ramp(f, from: 0.72, over: 0.28))
                    .offset(y: 16)
            }
            UnevenRoundedRectangle(topLeadingRadius: 11, topTrailingRadius: 11, style: .continuous).fill(Palette.accent).frame(height: 16)
            HStack(spacing: 22) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(Color(white: 0.8)).frame(width: 4, height: 10) } }.offset(y: -4)
        }
        .foregroundStyle(Color(white: 0.12))
        .frame(width: 60, height: 60)
    }

    private func leaf(_ i: Int) -> some View {
        ZStack {
            UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous)
                .fill(Color(white: 0.96 - 0.05 * Double(i)))
            if i == 0 {
                Text(start, format: .dateTime.day()).font(.system(size: 25, weight: .bold, design: .rounded))
            } else {
                VStack(spacing: 6) { ForEach([34.0, 26, 30], id: \.self) { Capsule().fill(Color(white: 0.74)).frame(width: $0, height: 4) } }
            }
        }
    }

    private var countdown: some View {
        let left = Double(h.minutesLeft), from = left == 0 ? 5.0 : 10
        let x = calm ? 1 : Motion.ramp(t, from: 0.75, over: 1)
        let shown = from - (from - left) * Motion.easeOut(x)
        let now = left == 0 && x >= 1
        let pulse = now && !calm ? 1 + 0.05 * sin((t - 1.75) * 7) : 1
        return ZStack {
            Circle().stroke(.white.opacity(0.13), lineWidth: 4.5)
            Circle().trim(from: 0, to: now ? 1 : max(0, shown / 10))
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(shown > 0.05 || now ? 1 : 0)
            if now {
                Text("Now").font(.system(size: 17, weight: .bold, design: .rounded))
            } else {
                VStack(spacing: -2) {
                    Text("\(Int(shown.rounded()))").font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    Text("min").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .frame(width: 62, height: 62)
        .scaleEffect(pulse)
    }
}

/// A drive or card: it slides in, and the ring around it shows how full it is.
struct DriveView: View {
    static let impact = 0.5
    var h: Happening
    var drive: Drive
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let run = Motion.ramp(t, from: 0.08, over: Self.impact - 0.08)
        let away = calm ? 0 : 1 - run * run
        let used = drive.used.map { $0 * Motion.easeOut((hit - 0.1) / 1) }
        let full = (drive.used ?? 0) >= 0.9
        let knock = calm || hit < 0 ? 0 : sin(hit * 22) * exp(-hit * 6) * 7
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, tint: full ? Palette.peach : Palette.accent, impact: Self.impact) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().stroke(.white.opacity(0.13), lineWidth: 4.5).opacity(Motion.ramp(t, from: 0.3, over: 0.2))
                    Circle().trim(from: 0, to: used ?? Motion.easeOut((hit - 0.1) / 0.8))      // no sizes: a full ring says it's in
                        .stroke(full ? Palette.peach : Palette.accent, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(hit > 0.1 ? 1 : 0)
                    // Its speed, behind it.
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach([36.0, 58, 28], id: \.self) { Capsule().fill(.white.opacity(0.45)).frame(width: $0, height: 2.5) }
                    }
                    .fixedSize()
                    .offset(x: 58 + 200 * away)
                    .opacity(calm ? 0 : Motion.ramp(t, from: 0.08, over: 0.1) * (1 - Motion.ramp(hit, from: -0.04, over: 0.12)))
                    Image(systemName: drive.isCard ? "sdcard.fill" : "externaldrive.fill")
                        .font(.system(size: 27, weight: .medium))
                        .rotationEffect(.degrees(-16 * away - knock * 1.2))
                        .offset(x: 200 * away - knock)
                        .opacity(Motion.ramp(t, from: 0.05, over: 0.1))
                    if !calm { Sparks(q: Motion.ramp(hit, from: 0, over: 0.42), count: 9, from: 20, to: 50, tint: full ? Palette.peach : Palette.accent) }
                }
                .frame(width: 58, height: 58)
                Text(used.map { "\(Int(($0 * 100).rounded()))% full" } ?? " ")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(full ? Palette.peach : .white)
                    .opacity(Motion.ramp(hit, from: 0.05, over: 0.2))
            }
        }
    }
}

/// Back at the Mac: the padlock springs open.
struct UnlockView: View {
    static let impact = 0.55
    var h: Happening
    var t: Double
    var calm = false

    var body: some View {
        let hit = t - Self.impact
        let open = calm ? 1 : Motion.spring(hit, response: 0.42, damping: 0.48)
        // It strains for a moment first.
        let strain = calm || t < 0.32 || hit > 0 ? 0 : sin(t * 70) * 2.2
        let live = !calm && hit > 0
        MomentStage(t: t, calm: calm, title: h.title, detail: h.detail, impact: Self.impact) {
            ZStack {
                Shackle()
                    .stroke(Color(white: 0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 25, height: 30)
                    .rotationEffect(.degrees(26 * open), anchor: .bottomTrailing)
                    .offset(y: -17 - 7 * open)
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.accent, Palette.accent.opacity(0.78)], startPoint: .top, endPoint: .bottom))
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.black))
                    .overlay {
                        VStack(spacing: -2) { Circle().frame(width: 9, height: 9); Capsule().frame(width: 4, height: 10) }
                            .foregroundStyle(Palette.onAccent.opacity(0.85))
                            .rotationEffect(.degrees(90 * (calm ? 0 : min(1, max(0, open)))))
                    }
                    .frame(width: 48, height: 37)
                    .offset(y: 13)
                if live { Sparks(q: Motion.ramp(hit, from: 0, over: 0.45), count: 11, from: 30, to: 62) }
            }
            .scaleEffect((calm ? 1 : max(0.01, Motion.spring(t - 0.05, response: 0.42, damping: 0.62))) + (live ? 0.12 * sin(hit * 16) * exp(-hit * 6) : 0))
            .opacity(Motion.ramp(t, from: 0.04, over: 0.12))
            .rotationEffect(.degrees(strain))
            .offset(y: 1)
        }
    }
}

/// The arch of a padlock.
private struct Shackle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let radius = r.width / 2
        p.move(to: CGPoint(x: r.minX, y: r.maxY - 6))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        return p
    }
}
