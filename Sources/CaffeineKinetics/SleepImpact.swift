import Foundation

/// A model projection. The verdict compares active amounts with a configurable
/// planning guide and cannot predict an individual's sleep quality.
public struct SleepImpact: Sendable {
    public enum Verdict: Sendable { case safe, borderline, disruptive }
    public struct Sample: Sendable {
        public let time: Date
        public let baseline, projected: Double
    }

    public let bedtime: Date
    public let now: Date
    /// Instantaneous amounts, which may still be increasing at bedtime.
    public let baselineAtBedtimeMg, projectedAtBedtimeMg: Double
    public var deltaAtBedtimeMg: Double { projectedAtBedtimeMg - baselineAtBedtimeMg }
    public let baselineClearBy, clearBy: Date?
    public let peak: (time: Date, mg: Double)
    /// Maximum projected active amount from bedtime onward, including scheduled doses.
    public let sleepPeak: (time: Date, mg: Double)
    public let verdict: Verdict
    /// Largest portion in 0.05-cup increments up to two cups below the guide.
    public let maxSafePortion: Double
    public let latestFullCupCutoff: Date?
    public let samples: [Sample]
}

extension CaffeineKinetics {
    /// The baseline includes previously logged future cups. A nil result means the
    /// proposed drink is outside the simulation window, never a zero-impact cup.
    public static func predictSleepImpact(
        doses: [CaffeineDose], now: Date, drinkAt: Date, bedtime: Date,
        mgPerCup: Double, cups: Double, parameters p: CaffeineParameters = .standard
    ) -> SleepImpact? {
        guard now <= drinkAt, drinkAt < bedtime, mgPerCup.isFinite, mgPerCup > 0,
              cups.isFinite, cups > 0, (cups * mgPerCup).isFinite else { return nil }
        let start = now.addingTimeInterval(-9000)
        let base = doses.filter { start.timeIntervalSince($0.date) <= p.lookbackWindow }
        let projected = base + [CaffeineDose(date: drinkAt, caffeineMg: mgPerCup * cups)]
        func level(_ list: [CaffeineDose], _ time: Date) -> Double {
            plasmaConcentration(doses: list, at: time, parameters: p)
        }
        let line = p.sleepFriendlyMg
        let baselinePeak = milestones(base, from: bedtime, parameters: p, includeClearance: false).peak
        let sleepPeak = milestones(projected, from: bedtime, parameters: p, includeClearance: false).peak

        // Changing the portion can move the crest, so re-solve each trial.
        func belowGuide(at time: Date, portion: Double) -> Bool {
            let trial = base + [CaffeineDose(date: time, caffeineMg: mgPerCup * portion)]
            return milestones(trial, from: bedtime, parameters: p, includeClearance: false).peak.mg < line
        }
        var steps = 0
        var upper = 41
        while upper - steps > 1 {
            let mid = (steps + upper) / 2
            if belowGuide(at: drinkAt, portion: Double(mid) / 20) { steps = mid }
            else { upper = mid }
        }

        // On the declining side an earlier cup reduces every post-bedtime sample.
        func cutoff() -> Date? {
            guard baselinePeak.mg < line else { return nil }
            if belowGuide(at: bedtime, portion: 1) { return bedtime }
            var low = p.singleDosePeakSeconds
            var high = p.lookbackWindow
            guard belowGuide(at: bedtime.addingTimeInterval(-high), portion: 1) else { return nil }
            for _ in 0..<40 {
                let mid = (low + high) / 2
                if belowGuide(at: bedtime.addingTimeInterval(-mid), portion: 1) { high = mid }
                else { low = mid }
            }
            return bedtime.addingTimeInterval(-high)
        }

        let future = milestones(projected, from: now, parameters: p)
        let peak = drinkAt == now ? future.peak :
            milestones(projected, from: drinkAt, parameters: p, includeClearance: false).peak
        let clear = future.clear
        let end = max(bedtime.addingTimeInterval(7200),
                      min((clear ?? bedtime).addingTimeInterval(3600), bedtime.addingTimeInterval(19800)))
        var times = Set((0...96).map { start.addingTimeInterval(end.timeIntervalSince(start) * Double($0) / 96) })
        times.formUnion([now, drinkAt, bedtime, peak.time, sleepPeak.time])
        return SleepImpact(
            bedtime: bedtime, now: now, baselineAtBedtimeMg: level(base, bedtime), projectedAtBedtimeMg: level(projected, bedtime),
            baselineClearBy: milestones(base, from: now, parameters: p).clear, clearBy: clear, peak: peak,
            sleepPeak: sleepPeak,
            verdict: sleepPeak.mg < line ? .safe : sleepPeak.mg <= p.notableActiveMg ? .borderline : .disruptive,
            maxSafePortion: Double(steps) / 20, latestFullCupCutoff: cutoff(),
            samples: times.sorted().map { .init(time: $0, baseline: level(base, $0), projected: level(projected, $0)) }
        )
    }
}
