import BrimKit
import SwiftUI

/// Draws a moment at a point in time. Each one is worked out from `date`, so any frame can be drawn
/// (and checked) by itself.
struct MomentView: View {
    nonisolated static let size = CGSize(width: 320, height: 176)    // the notch itself included

    var moment: Moment
    var date: Date
    /// Reduce Motion: no flying or bouncing, only the filling.
    var calm = false

    var body: some View {
        switch moment {
        case .headphones(let a): ArrivalView(arrival: a, date: date, calm: calm)
        case .power(let p): PowerView(moment: p, date: date, calm: calm)
        case .happening(let h): happening(h, date.timeIntervalSince(h.startedAt))
        }
    }

    @ViewBuilder private func happening(_ h: Happening, _ t: Double) -> some View {
        switch h.what {
        case .timer: TimerDoneView(h: h, t: t, calm: calm)
        case .batteryLow(let r): BatteryLowView(h: h, reading: r, t: t, calm: calm)
        case .batteryFull(let r): BatteryFullView(h: h, reading: r, t: t, calm: calm)
        case .meeting(_, let start, _): MeetingView(h: h, start: start, t: t, calm: calm)
        case .drive(let d): DriveView(h: h, drive: d, t: t, calm: calm)
        case .unlocked: UnlockView(h: h, t: t, calm: calm)
        case .airDrop(let f, let sent): AirDropView(h: h, files: f, sent: sent, t: t, calm: calm)
        case .download(let f): DownloadView(h: h, files: f, t: t, calm: calm)
        }
    }
}

/// What every moment shares: a picture with a glow and ripples behind it, a title and a line below.
struct MomentStage<Picture: View>: View {
    var t: Double
    var calm: Bool
    var title: String, detail: String
    var tint: Color = Palette.accent
    /// Where the ripples start, from the middle.
    var source: CGFloat = 0
    /// When things meet, and the ripples start.
    var impact = 0.5
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                glow
                if !calm { ripples }
                picture
            }
            .frame(height: 78)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 24)
            .opacity(Motion.ramp(t, from: 0.65, over: 0.3))
            .offset(y: calm ? 0 : 10 * (1 - Motion.spring(t - 0.65, response: 0.5, damping: 0.7)))
        }
        .padding(.top, 12)
        .frame(width: MomentView.size.width)
        .foregroundStyle(.white)
        .accessibilityElement()
        .accessibilityLabel("\(title). \(detail)")
    }

    private var glow: some View {
        let landing = exp(-pow((t - impact - 0.1) * 2.6, 2))
        return RadialGradient(colors: [tint.opacity(0.16 + 0.34 * landing), .clear], center: .center, startRadius: 2, endRadius: 120)
            .frame(width: 280, height: 200)
            .opacity(Motion.ramp(t, from: 0.2, over: 0.4))
            .allowsHitTesting(false)
    }

    private var ripples: some View {
        ForEach(0..<3, id: \.self) { i in
            let q = Motion.ramp(t, from: impact + Double(i) * 0.17, over: 1.1)
            Circle().stroke(tint.opacity(q > 0 ? 0.6 * (1 - q) : 0), lineWidth: 1.5)
                .frame(width: 60 + 230 * Motion.easeOut(q), height: 60 + 230 * Motion.easeOut(q))
        }
        .frame(width: 0, height: 0)
        .offset(x: source, y: -9)
    }
}

/// Short dashes flying off the point where things meet, `q` of the way out.
struct Sparks: View {
    var q: Double
    var count = 9
    var from: CGFloat = 10, to: CGFloat = 44
    var tint = Palette.accent
    /// Below 1 they fly out in an oval, around something wide.
    var squash: CGFloat = 1

    var body: some View {
        ForEach(0..<count, id: \.self) { i in
            let angle = Double(i) / Double(count) * 2 * .pi + 0.2
            let far = from + (to - from) * Motion.easeOut(q)
            Capsule().fill(i % 2 == 0 ? tint : .white)
                .frame(width: 9 * (1 - q) + 1, height: 2.5)
                .rotationEffect(.radians(atan2(sin(angle) * squash, cos(angle))))
                .offset(x: cos(angle) * far, y: sin(angle) * far * squash)
        }
        .frame(width: 0, height: 0)
        .opacity(q > 0 && q < 1 ? 1 - q * q : 0)
    }
}

/// The battery all the power moments share, filled like a glass.
struct BatteryPicture: View {
    var level: Double
    var swell: Double
    var phase: Double
    /// The bolt beside the number, 0…1 (and a little over, while it springs).
    var bolt = 0.0
    var tint = Palette.accent
    var onTint = Palette.onAccent
    var nubFull = false

    var body: some View {
        let liquid = Liquid(level: level, swell: swell, phase: phase)
        HStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(.white.opacity(0.07))
                liquid.fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)).padding(4)
                // White over the empty part, dark (or white, on a deep colour) over the full one.
                label.foregroundStyle(.white)
                label.foregroundStyle(onTint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .mask { liquid.padding(4) }
                RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 2)
            }
            .frame(width: 116, height: 52)
            UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4).fill(nubFull ? tint : .white.opacity(0.35)).frame(width: 5, height: 18)
        }
    }

    private var label: some View {
        HStack(spacing: 3 * max(0, min(1, bolt))) {
            Image(systemName: "bolt.fill").font(.system(size: 15, weight: .bold))
                .scaleEffect(max(0.01, bolt)).frame(width: 14 * max(0, min(1, bolt))).opacity(bolt > 0.02 ? 1 : 0)
            Text("\(Int((level * 100).rounded()))%").font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit()).fixedSize()
        }
    }
}
