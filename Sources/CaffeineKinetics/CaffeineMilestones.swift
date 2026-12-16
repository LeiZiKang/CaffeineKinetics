import Foundation

extension CaffeineKinetics {
    typealias Crest = (time: Date, mg: Double)

    /// Between dose starts and expirations the sum is a difference of two
    /// exponentials. Its derivative has at most one zero, always a maximum.
    static func milestones(
        _ doses: [CaffeineDose], from start: Date, parameters p: CaffeineParameters,
        includeClearance: Bool = true
    ) -> (peak: Crest, clear: Date?) {
        let relevant = doses.filter { $0.caffeineMg > 0 && start.timeIntervalSince($0.date) <= p.lookbackWindow }
        func level(_ time: Date) -> Double {
            plasmaConcentration(doses: relevant, at: time, parameters: p)
        }
        var peak = (time: start, mg: level(start))
        var lastAbove: Date? = peak.mg > p.sleepFriendlyMg ? start : nil
        let boundaries = Set(relevant.flatMap { [$0.date, $0.date.addingTimeInterval(p.lookbackWindow)] }
            .filter { $0 > start }).sorted()
        // After the last individual peak all terms decline. Expirations can
        // only lower the level, so no later interval can contain a new crest.
        let lastPeak = (relevant.map(\.date).max() ?? start).addingTimeInterval(p.singleDosePeakSeconds)
        var left = start
        for right in boundaries {
            if left >= lastPeak { break }
            let top = intervalPeak(relevant, from: left, through: right, parameters: p)
            let mg = level(top)
            if mg > peak.mg { peak = (top, mg) }
            if mg > p.sleepFriendlyMg { lastAbove = top }
            left = right
        }
        guard includeClearance, var low = lastAbove else { return (peak, nil) }

        // No later interval can rise above the line. One extra second brackets
        // even a discontinuous drop immediately after the inclusive lookback.
        var high = (boundaries.last ?? start).addingTimeInterval(1)
        for _ in 0..<64 {
            let mid = low.addingTimeInterval(high.timeIntervalSince(low) / 2)
            if mid == low || mid == high { break }
            if level(mid) > p.sleepFriendlyMg { low = mid } else { high = mid }
        }
        return (peak, high)
    }

    private static func intervalPeak(
        _ doses: [CaffeineDose], from left: Date, through right: Date, parameters p: CaffeineParameters
    ) -> Date {
        let ka = p.effectiveAbsorptionRatePerHour
        let ke = p.eliminationRatePerHour
        var absorption = 0.0
        var elimination = 0.0
        for dose in doses {
            let age = left.timeIntervalSince(dose.date)
            guard age >= 0, age < p.lookbackWindow else { continue }
            absorption += dose.caffeineMg * exp(-ka * (age / 3600))
            elimination += dose.caffeineMg * exp(-ke * (age / 3600))
        }
        guard ka * absorption > ke * elimination else { return left }
        let hours = log((ka * absorption) / (ke * elimination)) / (ka - ke)
        return min(right, left.addingTimeInterval(hours * 3600))
    }
}
