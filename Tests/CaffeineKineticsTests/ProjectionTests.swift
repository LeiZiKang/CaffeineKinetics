import Foundation
import Testing
@testable import CaffeineKinetics

@Suite("Caffeine projections")
struct ProjectionTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func dose(_ hours: Double, _ mg: Double) -> CaffeineDose {
        CaffeineDose(date: now.addingTimeInterval(hours * 3600), caffeineMg: mg)
    }

    private func checkCrossing(
        _ date: Date?, doses: [CaffeineDose], parameters p: CaffeineParameters = .standard
    ) throws {
        let clear = try #require(date)
        let before = clear.addingTimeInterval(-0.01)
        #expect(CaffeineKinetics.plasmaConcentration(doses: doses, at: before, parameters: p) > p.sleepFriendlyMg)
        #expect(CaffeineKinetics.plasmaConcentration(doses: doses, at: clear, parameters: p) <= p.sleepFriendlyMg)
    }

    @Test("Bedtime verdict and portion account for absorption after lights out", arguments: [1, 5, 15])
    func espressoBeforeBed(minutes: Int) throws {
        for mg in [144.0, 288.0] {
            let bedtime = now.addingTimeInterval(Double(minutes) * 60)
            let impact = try #require(CaffeineKinetics.predictSleepImpact(
                doses: [], now: now, drinkAt: now, bedtime: bedtime, mgPerCup: mg, cups: 1
            ))
            #expect(impact.verdict == .disruptive)
            #expect(impact.sleepPeak.time > bedtime)
            #expect(impact.sleepPeak.mg > impact.projectedAtBedtimeMg)
            #expect(impact.sleepPeak.mg * impact.maxSafePortion < 50)
            #expect(impact.sleepPeak.mg * (impact.maxSafePortion + 0.05) >= 50)
            let cutoff = try #require(impact.latestFullCupCutoff)
            #expect(cutoff < now)
            let level = CaffeineKinetics.plasmaConcentration(
                doses: [CaffeineDose(date: cutoff, caffeineMg: mg)], at: bedtime
            )
            #expect(level < 50 && level > 49.999)
            try checkCrossing(impact.clearBy, doses: [dose(0, mg)])
        }
    }

    @Test("A scheduled baseline can dominate the sleep window after bedtime")
    func scheduledBaseline() throws {
        let scheduled = dose(3, 144)
        let impact = try #require(CaffeineKinetics.predictSleepImpact(
            doses: [scheduled], now: now, drinkAt: now, bedtime: dose(2, 0).date, mgPerCup: 4, cups: 1
        ))
        #expect(impact.baselineAtBedtimeMg == 0)
        #expect(impact.projectedAtBedtimeMg < 4)
        #expect(impact.sleepPeak.time > scheduled.date)
        #expect(impact.verdict == .disruptive)
        #expect(impact.maxSafePortion == 0)
        #expect(impact.latestFullCupCutoff == nil)
        try checkCrossing(impact.baselineClearBy, doses: [scheduled])
        try checkCrossing(impact.clearBy, doses: [scheduled, dose(0, 4)])
    }

    @Test("A declining bedtime exposure can stay below the guide")
    func earlyCup() throws {
        let impact = try #require(CaffeineKinetics.predictSleepImpact(
            doses: [], now: now, drinkAt: now, bedtime: dose(10, 0).date, mgPerCup: 144, cups: 1
        ))
        #expect(impact.verdict == .safe)
        #expect(impact.sleepPeak.time == impact.bedtime)
        #expect(impact.maxSafePortion >= 1)
        #expect(impact.peak.mg > 100)
    }

    @Test("A smaller evening cup has its own crest and falling crossing", arguments: [72.0, 96.0])
    func eveningShot(mg: Double) throws {
        for gap in [8.0, 10.0, 11.0] {
            let morning = dose(-gap, 144)
            let doses = [dose(0, mg), morning]
            let report = CaffeineKinetics.evaluate(doses: doses, at: now)
            #expect(report.plasmaMg < 50)
            #expect(report.phase == .onset)
            let peak = try #require(report.peakAt)
            #expect(peak > now)
            #expect(abs(CaffeineKinetics.plasmaRatePerHour(doses: doses, at: peak)) < 0.0001)
            try checkCrossing(report.clearBy, doses: doses)
            for offset in [-1.0, 0, 1, 600] {
                let sample = peak.addingTimeInterval(offset)
                let during = CaffeineKinetics.evaluate(doses: doses, at: sample)
                #expect(during.phase == .peak)
                #expect(during.peakAt == peak)
                #expect(CaffeineKinetics.snapshot(doses: doses, at: sample).phase == .peak)
            }
            #expect(CaffeineKinetics.evaluate(doses: doses, at: peak.addingTimeInterval(1800)).phase == .decay)
        }
    }

    @Test("The scalar classifier rejects a stale historical chart peak")
    func historicalChartMaximum() {
        for mg in [4.0, 72.0] {
            let doses = [dose(-10, 144), dose(0, mg)]
            let sample = now.addingTimeInterval(mg == 4 ? 60 : 47 * 60)
            let phase = CaffeineKinetics.classifyPhase(
                plasmaMg: CaffeineKinetics.plasmaConcentration(doses: doses, at: sample),
                ratePerHour: CaffeineKinetics.plasmaRatePerHour(doses: doses, at: sample),
                peakMg: 129, peakAt: dose(-9.2, 0).date, latestDose: now, at: sample
            )
            #expect(phase == (mg == 4 ? .tail : .peak))
        }
    }

    @Test("A trace dose cannot borrow a morning cup's effect")
    func traceDose() {
        let doses = [dose(-9, 144), dose(0, 4)]
        for minute in [0.0, 1, 5, 15, 16, 25] {
            let time = now.addingTimeInterval(minute * 60)
            #expect(CaffeineKinetics.evaluate(doses: doses, at: time).phase == .tail)
            #expect(CaffeineKinetics.snapshot(doses: doses, at: time).phase == .tail)
        }
    }

    @Test("Several small intakes within 15 minutes can form a significant cluster")
    func recentCluster() {
        let doses = [dose(-9, 144), dose(-0.1, 8), dose(0, 8)]
        #expect(CaffeineKinetics.snapshot(doses: doses, at: now).phase == .onset)
    }

    @Test("A future dose below the guide cannot delay an earlier crossing")
    func lateTrace() throws {
        let doses = [dose(0, 144), dose(20, 4)]
        let report = CaffeineKinetics.evaluate(doses: doses, at: now)
        let clear = try #require(report.clearBy)
        #expect(clear < doses[1].date)
        try checkCrossing(clear, doses: doses)
    }

    @Test("History is selected separately for every curve point")
    func history() throws {
        for p in [CaffeineParameters.standard, .fastMetabolizer, .slowMetabolizer] {
            #expect(p.lookbackWindow == 48 * 3600)
            let doses = [dose(-31, 144), dose(-55, 144)]
            let report = CaffeineKinetics.evaluate(doses: doses, at: now, parameters: p)
            let first = try #require(report.curve.first)
            #expect(first.date == dose(-12, 0).date)
            #expect(first.plasmaMg > report.plasmaMg && report.plasmaMg > 0)
            for point in report.curve {
                let expected = CaffeineKinetics.plasmaConcentration(doses: doses, at: point.date, parameters: p)
                #expect(abs(point.plasmaMg - expected) < 1e-8)
            }
        }
    }

    @Test("A scheduled dose affects only future samples and sets final clearance")
    func scheduledDose() throws {
        let future = dose(10, 144)
        for doses in [[future], [future, dose(-2, 144)]] {
            let report = CaffeineKinetics.evaluate(doses: doses, at: now)
            #expect(report.latestDoseDate == doses.filter { $0.date <= now }.first?.date)
            #expect(report.curve.contains { $0.date == future.date })
            #expect(report.curve.contains { $0.date > future.date && $0.plasmaMg > 100 })
            let clear = try #require(report.clearBy)
            #expect(clear > future.date)
            try checkCrossing(clear, doses: doses)
        }
    }

    @Test("Scheduled cups near the chart edge appear even without a crossing")
    func lateScheduledTrace() {
        let report = CaffeineKinetics.evaluate(doses: [dose(13, 4)], at: now)
        #expect(report.phase == .clear)
        #expect(report.clearBy == nil)
        #expect(report.curve.contains { $0.plasmaMg > 3 })
    }

    @Test("Slow clearance extends beyond 24 hours")
    func longTail() throws {
        let doses = [dose(0, 600)]
        let report = CaffeineKinetics.evaluate(doses: doses, at: now, parameters: .slowMetabolizer)
        let clear = try #require(report.clearBy)
        #expect(clear.timeIntervalSince(now) > 24 * 3600)
        try checkCrossing(clear, doses: doses, parameters: .slowMetabolizer)
    }

    @Test("The last crossing may occur at the inclusive lookback boundary")
    func expiry() throws {
        let p = CaffeineParameters(minimumActiveMg: 0, sleepFriendlyMg: 0.01)
        let doses = [dose(-48, 144)]
        let clear = CaffeineKinetics.findClearBy(doses: doses, from: now, peakAt: nil, parameters: p)
        try checkCrossing(clear, doses: doses, parameters: p)
        #expect(CaffeineKinetics.plasmaConcentration(doses: doses, at: now, parameters: p) > p.sleepFriendlyMg)
    }

    @Test("Touching the guide without exceeding it has no falling crossing")
    func thresholdTie() {
        var p = CaffeineParameters.standard
        let doses = [dose(0, 72)]
        let peak = now.addingTimeInterval(p.singleDosePeakSeconds)
        p.sleepFriendlyMg = CaffeineKinetics.plasmaConcentration(doses: doses, at: peak)
        #expect(CaffeineKinetics.findClearBy(doses: doses, from: now, peakAt: nil, parameters: p) == nil)
    }
}
