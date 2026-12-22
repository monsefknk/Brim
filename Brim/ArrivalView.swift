import BrimKit
import SwiftUI

/// Headphones connecting: the buds swing in from both sides and meet, ripples spread, then a ring
/// around each fills to its battery level and the case pops up beside them.
/// Everything is worked out from `date`, so any frame can be drawn (and checked) by itself.
struct ArrivalView: View {
    var arrival: HeadphoneArrival
    var date: Date
    /// Reduce Motion: no flying or bouncing, only the rings.
    var calm = false

    private var t: Double { date.timeIntervalSince(arrival.startedAt) }

    var body: some View {
        MomentStage(t: t, calm: calm, title: arrival.name, detail: "Connected") {
            if arrival.kind.hasBuds { buds } else { single }
        }
    }

    // MARK: Buds and case

    private var buds: some View {
        let fly = calm ? 1 : Motion.spring(t - 0.12, response: 0.62, damping: 0.62)
        let away = 1 - fly
        // The case makes the buds move over.
        let caseIn = arrival.readings[.case].map { calm ? 1 : Motion.spring(date.timeIntervalSince($0.at), response: 0.55, damping: 0.66) } ?? 0
        let seen = Motion.ramp(t, from: 0.1, over: 0.15)
        return ZStack {
            pod(.left).rotationEffect(.degrees(-110 * away)).offset(x: -44 - 44 * caseIn - 150 * away, y: -30 * away).opacity(seen)
            pod(.right).rotationEffect(.degrees(110 * away)).offset(x: 44 - 44 * caseIn + 150 * away, y: -30 * away).opacity(seen)
            if caseIn > 0 {
                pod(.case).scaleEffect(max(0.01, 0.3 + 0.7 * caseIn)).offset(x: 88, y: 46 * (1 - caseIn)).opacity(min(1, caseIn * 2))
            }
        }
    }

    private var single: some View {
        let grow = calm ? 1 : Motion.spring(t - 0.12, response: 0.6, damping: 0.55)
        let shake = calm || t < 0.4 ? 0 : sin((t - 0.4) * 20) * exp(-(t - 0.4) * 4.5) * 12
        return pod(.whole).scaleEffect(max(0.01, grow)).rotationEffect(.degrees(shake)).opacity(Motion.ramp(t, from: 0.1, over: 0.15))
    }

    /// An icon in its ring, with the level counting up below.
    private func pod(_ part: HeadphonePart) -> some View {
        let reading = arrival.readings[part].flatMap { $0.at <= date ? $0 : nil }     // not before the landing
        let filled = reading.map { $0.level * Motion.easeOut(date.timeIntervalSince($0.at) / 0.9) }
        let ring = Motion.ramp(t, from: 0.6, over: 0.3)
        // No level to wait for (many headphones never send one): a full ring says it's connected.
        let gaveUp = reading == nil ? Motion.easeOut((t - 2.4) / 0.6) : 0
        let low = (reading?.level ?? 1) <= 0.2
        let bump = calm ? 1 : 1 + 0.14 * sin(.pi * Motion.ramp(t, from: 0.42, over: 0.34))
        return VStack(spacing: 5) {
            ZStack {
                Circle().stroke(.white.opacity(0.13 * ring), lineWidth: 4)
                if reading == nil, gaveUp == 0 {
                    Circle().trim(from: 0, to: 0.2)
                        .stroke(Palette.accent.opacity(0.75 * Motion.ramp(t, from: 0.85, over: 0.3)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(t * 320))
                }
                Circle().trim(from: 0, to: filled ?? gaveUp)
                    .stroke(low ? Palette.peach : Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity((filled ?? gaveUp) > 0 ? 1 : 0)
                Image(systemName: arrival.kind.symbol(part))
                    .font(.system(size: part == .case ? 21 : 30, weight: .medium))
                    .scaleEffect(bump)
            }
            .frame(width: 54, height: 54)
            Text(filled.map { "\(Int(($0 * 100).rounded()))%" } ?? " ")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(low ? Palette.peach : .white)
        }
    }
}
