import BrimKit
import SwiftUI

/// The charger going in: the plug flies in, hits the battery, and the battery fills up like a glass.
/// Going out: the plug is pulled away and the battery slides back to the middle.
struct PowerView: View {
    var moment: PowerMoment
    var date: Date
    var calm = false

    private var t: Double { date.timeIntervalSince(moment.startedAt) }
    private var tint: Color { moment.reading.percent <= 20 ? Palette.peach : Palette.accent }

    var body: some View {
        let hit = t - PowerMoment.contact
        let level = Double(moment.reading.percent) / 100
        let filled = moment.connected ? level * Motion.easeOut((hit - 0.08) / 1.5) : level
        // Beside the cable while plugged in, in the middle otherwise.
        let beside = moment.connected ? 1 : (calm ? 0 : 1 - Motion.spring(hit - 0.12, response: 0.6, damping: 0.65))
        let knock = calm || hit < 0 ? 0 : sin(hit * 24) * exp(-hit * 6) * 7
        MomentStage(t: t, calm: calm, title: moment.title, detail: moment.detail, tint: tint, source: 28, impact: PowerMoment.contact) {
            ZStack {
                cable(hit)
                battery(filled, hit)
                    .scaleEffect(calm ? 1 : 0.6 + 0.4 * Motion.spring(t - 0.05, response: 0.45, damping: 0.7))
                    .opacity(Motion.ramp(t, from: 0.05, over: 0.2))
                    .offset(x: -34 * beside + (moment.connected ? -knock : knock))
                if !calm { Sparks(q: Motion.ramp(hit, from: 0, over: 0.42), tint: tint).offset(x: 30) }
            }
            .offset(y: -4)
        }
    }

    // MARK: Battery

    private func battery(_ filled: Double, _ hit: Double) -> some View {
        // The liquid sloshes when the plug lands, then settles to a slow swell.
        let swell = calm ? 0 : 1.2 + 5 * exp(-max(0, hit) * 1.3) * (hit > 0 ? 1 : 0)
        let bolt = moment.connected ? (calm ? 1 : Motion.spring(hit - 0.2, response: 0.45, damping: 0.5)) : 1 - Motion.ramp(hit, from: 0, over: 0.2)
        return BatteryPicture(level: filled, swell: swell, phase: t * 5, bolt: bolt, tint: tint,
                              onTint: moment.reading.percent <= 20 ? Color(white: 0.08) : Palette.onAccent)
    }

    // MARK: Plug

    /// The plug and its cable, running off the panel's right edge.
    private func cable(_ hit: Double) -> some View {
        let gone: Double                         // 0 in the battery, 1 off the panel
        if calm {
            gone = moment.connected ? 0 : 1
        } else if moment.connected {
            let run = Motion.ramp(t, from: 0.12, over: PowerMoment.contact - 0.12)
            gone = 1 - run * run                 // speeds up until it hits
        } else {
            let pull = Motion.ramp(hit, from: 0, over: 0.45)
            gone = pull * pull
        }
        return HStack(spacing: -1) {
            HStack(spacing: 0) {
                VStack(spacing: 9) { Capsule().frame(width: 11, height: 3.5); Capsule().frame(width: 11, height: 3.5) }
                    .foregroundStyle(Color(white: 0.7))
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 11, topTrailingRadius: 11)
                    .fill(LinearGradient(colors: [.white, Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 24, height: 28)
            }
            Capsule().fill(Color(white: 0.62)).frame(width: 160, height: 5)
        }
        .fixedSize()
        .offset(x: 124 + 170 * gone)
        .opacity(Motion.ramp(t, from: 0.05, over: 0.1))
    }
}

/// Filled from the left up to `level`, with a wavy edge.
struct Liquid: Shape {
    var level: Double, swell: Double, phase: Double
    func path(in r: CGRect) -> Path {
        guard level > 0.001 else { return Path() }
        // Flat when full: there's no surface left to move.
        let edge = r.minX + r.width * level, wave = swell * min(1, (1 - level) * 8)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        for i in 0...16 {
            let y = Double(i) / 16
            p.addLine(to: CGPoint(x: max(r.minX, edge + wave * sin(y * 2 * .pi * 1.1 + phase)), y: r.minY + r.height * y))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
