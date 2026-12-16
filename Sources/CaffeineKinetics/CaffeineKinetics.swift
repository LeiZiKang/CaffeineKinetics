import Foundation

/// Pure, stateless one-compartment Bateman caffeine pharmacokinetic calculator.
///
/// Models each oral caffeine dose with first-order absorption (`k_a`) and first-order
/// plasma elimination (`k_e = ln(2) / halfLife`), superposing all doses within `lookbackWindow`:
///
///     C(t) = Σ D_i · [k_a / (k_a - k_e)] · (e^(-k_e · t_i) - e^(-k_a · t_i))
public enum CaffeineKinetics: Sendable {
    /// Evaluates plasma-equivalent caffeine (mg) at `date` across all prior doses within `lookbackWindow`.
    public static func plasmaConcentration(
        doses: [CaffeineDose],
        at date: Date,
        parameters: CaffeineParameters = .standard
    ) -> Double {
        let ka = parameters.effectiveAbsorptionRatePerHour
        let ke = parameters.eliminationRatePerHour
        let scale = parameters.batemanScale
        return doses.reduce(0.0) { total, dose in
            let elapsedSeconds = date.timeIntervalSince(dose.date)
            guard elapsedSeconds > 0, elapsedSeconds <= parameters.lookbackWindow else { return total }
            let hours = elapsedSeconds / 3600.0
            let level = dose.caffeineMg * scale * (exp(-ke * hours) - exp(-ka * hours))
            return total + max(level, 0)
        }
    }

    /// Evaluates the instantaneous rate of change `dC/dt` (mg/hour) at `date`.
    public static func plasmaRatePerHour(
        doses: [CaffeineDose],
        at date: Date,
        parameters: CaffeineParameters = .standard
    ) -> Double {
        let ka = parameters.effectiveAbsorptionRatePerHour
        let ke = parameters.eliminationRatePerHour
        let scale = parameters.batemanScale
        return doses.reduce(0.0) { total, dose in
            let elapsedSeconds = date.timeIntervalSince(dose.date)
            guard elapsedSeconds >= 0, elapsedSeconds <= parameters.lookbackWindow else { return total }
            let hours = elapsedSeconds / 3600.0
            let derivative = dose.caffeineMg * scale * (ka * exp(-ka * hours) - ke * exp(-ke * hours))
            return total + derivative
        }
    }

    /// Evaluates a lightweight single-point snapshot at any `date` (past, present, or projected future).
    /// Useful for interactive curve scrubbers where only the active point changes per frame or crown detent.
    public static func snapshot(
        doses: [CaffeineDose],
        at date: Date,
        parameters: CaffeineParameters = .standard
    ) -> CaffeineSnapshot {
        let state = currentState(doses, at: date, parameters: parameters)
        return CaffeineSnapshot(
            date: date,
            plasmaMg: state.mg,
            rateMgPerHour: state.rate,
            phase: state.phase,
            sleepFriendlyMg: parameters.sleepFriendlyMg
        )
    }

    /// Reports the latest intake crest, final clearance and sampled curve at `date`.
    public static func evaluate(
        doses: [CaffeineDose],
        at date: Date = Date(),
        parameters: CaffeineParameters = .standard
    ) -> CaffeineReport {
        let state = currentState(doses, at: date, parameters: parameters)
        let clearBy = findClearBy(doses: doses, from: date, peakAt: state.peak?.time, parameters: parameters)
        let curve = buildCurve(doses: doses, around: date, clearBy: clearBy, parameters: parameters)

        return CaffeineReport(
            evaluatedAt: date,
            parameters: parameters,
            phase: state.phase,
            plasmaMg: state.mg,
            rateMgPerHour: state.rate,
            peakMg: state.peak?.mg ?? 0,
            peakAt: state.peak?.time,
            clearBy: clearBy,
            latestDoseDate: state.latest,
            curve: curve
        )
    }

    /// Last downward crossing after all scheduled doses. Returns nil if the
    /// level never exceeds the threshold. A historical peak cannot bound this search.
    public static func findClearBy(
        doses: [CaffeineDose],
        from date: Date,
        peakAt _: Date?,
        parameters: CaffeineParameters = .standard
    ) -> Date? {
        milestones(doses, from: date, parameters: parameters).clear
    }

    /// Samples up to 12 hours of history and 14 hours of projected exposure.
    public static func buildCurve(
        doses: [CaffeineDose],
        around date: Date,
        clearBy: Date?,
        parameters: CaffeineParameters = .standard,
        stepCount: Int = 72
    ) -> [CaffeineCurvePoint] {
        let sorted = doses.filter {
            let age = date.timeIntervalSince($0.date)
            return age >= -14 * 3600 && age <= parameters.lookbackWindow + 12 * 3600
        }.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return [] }
        let earliest = sorted.first?.date ?? date
        let start = max(
            date.addingTimeInterval(-12 * 3600),
            min(date.addingTimeInterval(-6 * 3600), earliest.addingTimeInterval(-15 * 60))
        )
        let projectedEnd = (clearBy ?? date).addingTimeInterval(60 * 60)
        let lastCrest = (sorted.last?.date ?? date).addingTimeInterval(parameters.singleDosePeakSeconds)
        let end = min(date.addingTimeInterval(14 * 3600),
                      max(date.addingTimeInterval(10 * 3600), projectedEnd, lastCrest))
        let count = max(stepCount, 8)
        let step = end.timeIntervalSince(start) / Double(count)

        var rawDates: [Date] = (0...count).map { start.addingTimeInterval(Double($0) * step) }
        rawDates.append(date)
        let peakOffset = parameters.singleDosePeakSeconds
        for dose in sorted {
            for landmark in [dose.date, dose.date.addingTimeInterval(peakOffset)] where landmark >= start && landmark <= end {
                rawDates.append(landmark)
            }
        }
        // Preserve exact dose, cursor and peak timestamps even near a grid point.
        let sampleDates = Set(rawDates).sorted()
        return sampleDates.map { sample in
            let mg = plasmaConcentration(doses: sorted, at: sample, parameters: parameters)
            let rate = plasmaRatePerHour(doses: sorted, at: sample, parameters: parameters)
            return CaffeineCurvePoint(date: sample, plasmaMg: mg, rateMgPerHour: rate, isRising: rate > 5)
        }
    }

    /// Classifies pharmacokinetic phase from plasma level, slope, and peak proximity.
    public static func classifyPhase(
        plasmaMg: Double,
        ratePerHour: Double,
        peakMg: Double,
        peakAt: Date?,
        latestDose: Date?,
        at date: Date,
        parameters: CaffeineParameters = .standard
    ) -> CaffeinePhase {
        guard let latestDose else { return .clear }
        let sinceLatest = date.timeIntervalSince(latestDose)
        guard sinceLatest >= 0 else { return .clear }

        // A′ + ke·A = ka·Σ Di·exp(-ka·age). Rewind this absorption
        // component to the latest intake to separate it from old carryover.
        let ka = parameters.effectiveAbsorptionRatePerHour
        let absorbingMg = (ratePerHour + parameters.eliminationRatePerHour * plasmaMg) / ka
        let recentMg = sinceLatest <= parameters.singleDosePeakSeconds + 22 * 60
            ? absorbingMg * exp(ka * (sinceLatest / 3600)) : 0
        // Older callers may supply a chart maximum preceding the latest cup.
        // Recover the current interval's crest from the same two coefficients.
        var crest = peakAt
        if let peakAt, peakAt < latestDose, absorbingMg > 0 {
            let ke = parameters.eliminationRatePerHour
            let eliminatingMg = plasmaMg / parameters.batemanScale + absorbingMg
            let offset = log((ka * absorbingMg) / (ke * eliminatingMg)) / (ka - ke)
            crest = date.addingTimeInterval(offset * 3600)
        }
        return classifyPhase(
            plasmaMg: plasmaMg, ratePerHour: ratePerHour, peakMg: peakMg, peakAt: crest,
            at: date, sinceLatest: sinceLatest, recentMg: recentMg, parameters: parameters
        )
    }

    private static func classifyPhase(
        plasmaMg: Double, ratePerHour: Double, peakMg: Double, peakAt: Date?,
        at date: Date, sinceLatest: TimeInterval, recentMg: Double, parameters: CaffeineParameters
    ) -> CaffeinePhase {
        let significant = recentMg >= 15 - 1e-9
        if significant && sinceLatest <= 15 * 60 && peakMg >= 30 {
            return .onset
        }
        if significant, let peakAt, abs(date.timeIntervalSince(peakAt)) <= 22 * 60, plasmaMg >= 40 {
            return .peak
        }
        if significant && ratePerHour > 0 {
            return .onset
        }
        if plasmaMg < parameters.minimumActiveMg { return .clear }
        return plasmaMg >= parameters.sleepFriendlyMg ? .decay : .tail
    }

    private static func currentState(
        _ doses: [CaffeineDose], at date: Date, parameters p: CaffeineParameters
    ) -> (mg: Double, rate: Double, latest: Date?, peak: Crest?, phase: CaffeinePhase) {
        let active = doses.filter {
            let age = date.timeIntervalSince($0.date)
            return $0.caffeineMg > 0 && age >= 0 && age <= p.lookbackWindow
        }
        guard let latest = active.map(\.date).max() else { return (0, 0, nil, nil, .clear) }
        let mg = plasmaConcentration(doses: active, at: date, parameters: p)
        let rate = plasmaRatePerHour(doses: active, at: date, parameters: p)
        // Anchor the crest to the latest intake on both sides of its peak.
        let history = doses.filter { $0.date <= latest }
        let peak = milestones(history, from: latest, parameters: p, includeClearance: false).peak
        let recentMg = active.reduce(0.0) { total, dose in
            total + (latest.timeIntervalSince(dose.date) <= 15 * 60 ? dose.caffeineMg : 0)
        }
        let phase = classifyPhase(
            plasmaMg: mg, ratePerHour: rate, peakMg: peak.mg, peakAt: peak.time,
            at: date, sinceLatest: date.timeIntervalSince(latest), recentMg: recentMg, parameters: p
        )
        return (mg, rate, latest, peak, phase)
    }
}
