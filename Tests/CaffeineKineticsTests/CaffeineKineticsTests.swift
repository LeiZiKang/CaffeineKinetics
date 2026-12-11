import Foundation
import Testing
@testable import CaffeineKinetics

@Suite("CaffeineKinetics Bateman Model")
struct CaffeineKineticsTests {
    private let base = Date(timeIntervalSince1970: 1_796_884_200)

    @Test("Single 18 g Arabica dose peaks near 47 minutes and decays along 5-hour half-life")
    func singleCupPeakAndHalfLife() {
        let dose = CaffeineDose(date: base, beanGrams: 18)
        #expect(abs(dose.caffeineMg - 144.0) < 0.001)

        let peakMinutes = CaffeineParameters.standard.singleDosePeakSeconds / 60.0
        #expect(peakMinutes > 45 && peakMinutes < 50)

        let atZero = CaffeineKinetics.plasmaConcentration(doses: [dose], at: base)
        let atPeak = CaffeineKinetics.plasmaConcentration(
            doses: [dose],
            at: base.addingTimeInterval(CaffeineParameters.standard.singleDosePeakSeconds)
        )
        let atFiveHours = CaffeineKinetics.plasmaConcentration(
            doses: [dose],
            at: base.addingTimeInterval(5 * 3600)
        )
        let atTenHours = CaffeineKinetics.plasmaConcentration(
            doses: [dose],
            at: base.addingTimeInterval(10 * 3600)
        )

        #expect(atZero == 0)
        #expect(atPeak > 125 && atPeak < 135)
        #expect(atFiveHours > 70 && atFiveHours < 78)
        #expect(abs((atTenHours / atFiveHours) - 0.5) < 0.02)
    }

    @Test("Onset, peak, decay, tail, and clear phases transition cleanly")
    func phaseTransitions() {
        let dose = CaffeineDose(date: base, beanGrams: 18)

        let onset = CaffeineKinetics.evaluate(doses: [dose], at: base.addingTimeInterval(8 * 60))
        #expect(onset.phase == .onset)
        #expect(onset.rateMgPerHour > 0)

        let peak = CaffeineKinetics.evaluate(doses: [dose], at: base.addingTimeInterval(47 * 60))
        #expect(peak.phase == .peak)

        let decay = CaffeineKinetics.evaluate(doses: [dose], at: base.addingTimeInterval(4 * 3600))
        #expect(decay.phase == .decay)
        #expect(decay.rateMgPerHour < 0)

        let tail = CaffeineKinetics.evaluate(doses: [dose], at: base.addingTimeInterval(11 * 3600))
        #expect(tail.phase == .tail)
        #expect(tail.plasmaMg >= 15 && tail.plasmaMg < 50)

        let cleared = CaffeineKinetics.evaluate(doses: [dose], at: base.addingTimeInterval(18 * 3600))
        #expect(cleared.phase == .clear)
        #expect(cleared.plasmaMg < 15)
        #expect(cleared.clearBy == nil)
    }

    @Test("Stacked doses superpose linearly and shift sleep-friendly clearBy later")
    func stackedDosesSuperposition() {
        let first = CaffeineDose(date: base, beanGrams: 18)
        let second = CaffeineDose(date: base.addingTimeInterval(3 * 3600), beanGrams: 18)
        let probe = base.addingTimeInterval(4 * 3600)

        let c1 = CaffeineKinetics.plasmaConcentration(doses: [first], at: probe)
        let c2 = CaffeineKinetics.plasmaConcentration(doses: [second], at: probe)
        let combined = CaffeineKinetics.plasmaConcentration(doses: [first, second], at: probe)
        #expect(abs((c1 + c2) - combined) < 0.0001)

        let singleReport = CaffeineKinetics.evaluate(doses: [first], at: probe)
        let stackedReport = CaffeineKinetics.evaluate(doses: [first, second], at: probe)
        #expect(stackedReport.clearBy != nil)
        if let singleClear = singleReport.clearBy, let stackedClear = stackedReport.clearBy {
            #expect(stackedClear > singleClear)
        }
    }

    @Test("Custom CYP1A2 fast and slow half-lives change clearance time predictably")
    func customMetabolismHalfLives() {
        let dose = CaffeineDose(date: base, beanGrams: 18)
        let probe = base.addingTimeInterval(6 * 3600)

        let fast = CaffeineKinetics.plasmaConcentration(doses: [dose], at: probe, parameters: .fastMetabolizer)
        let standard = CaffeineKinetics.plasmaConcentration(doses: [dose], at: probe, parameters: .standard)
        let slow = CaffeineKinetics.plasmaConcentration(doses: [dose], at: probe, parameters: .slowMetabolizer)

        #expect(fast < standard)
        #expect(standard < slow)
    }

    @Test("Single-point snapshot matches full report and works for future scrubbing")
    func snapshotMatchesReportAndFutureScrub() {
        let dose = CaffeineDose(date: base, beanGrams: 18)
        let now = base.addingTimeInterval(90 * 60)

        let report = CaffeineKinetics.evaluate(doses: [dose], at: now)
        let snapNow = CaffeineKinetics.snapshot(doses: [dose], at: now)
        #expect(abs(snapNow.plasmaMg - report.plasmaMg) < 0.0001)
        #expect(abs(snapNow.rateMgPerHour - report.rateMgPerHour) < 0.0001)
        #expect(snapNow.phase == report.phase)
        #expect(snapNow.isAboveSleepThreshold)

        let future = base.addingTimeInterval(12 * 3600)
        let snapFuture = CaffeineKinetics.snapshot(doses: [dose], at: future)
        #expect(!snapFuture.isAboveSleepThreshold)
        #expect(snapFuture.sleepMarginMg < 0)
    }

    @Test("Empty doses produce clear report and empty curve")
    func emptyDoses() {
        let report = CaffeineKinetics.evaluate(doses: [], at: base)
        #expect(report.phase == .clear)
        #expect(report.plasmaMg == 0)
        #expect(report.clearBy == nil)
        #expect(report.curve.isEmpty)
    }

    @Test("Future doses after query time are excluded from plasma concentration")
    func futureDosesIgnored() {
        let futureDose = CaffeineDose(date: base.addingTimeInterval(3600), beanGrams: 18)
        #expect(CaffeineKinetics.plasmaConcentration(doses: [futureDose], at: base) == 0)
        #expect(CaffeineKinetics.plasmaRatePerHour(doses: [futureDose], at: base) == 0)
    }
}
