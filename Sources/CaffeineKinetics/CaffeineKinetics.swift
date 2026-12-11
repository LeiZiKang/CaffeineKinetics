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
        let relevant = relevantDoses(doses, at: date, parameters: parameters)
        let plasma = plasmaConcentration(doses: relevant, at: date, parameters: parameters)
        let rate = plasmaRatePerHour(doses: relevant, at: date, parameters: parameters)
        let (peakMg, peakAt) = findPeak(doses: relevant, around: date, parameters: parameters)
        let phase = classifyPhase(
            plasmaMg: plasma,
            ratePerHour: rate,
            peakMg: peakMg,
            peakAt: peakAt,
            latestDose: relevant.last?.date,
            at: date,
            parameters: parameters
        )
        return CaffeineSnapshot(
            date: date,
            plasmaMg: plasma,
            rateMgPerHour: rate,
            phase: phase,
            sleepFriendlyMg: parameters.sleepFriendlyMg
        )
    }

    /// Evaluates the complete pharmacokinetic report at `date`, including peak, `< 50 mg` clearance, and sampled curve.
    public static func evaluate(
        doses: [CaffeineDose],
        at date: Date = Date(),
        parameters: CaffeineParameters = .standard
    ) -> CaffeineReport {
        let relevant = relevantDoses(doses, at: date, parameters: parameters)
        let latestDose = relevant.last?.date
        let plasmaNow = plasmaConcentration(doses: relevant, at: date, parameters: parameters)
        let rateNow = plasmaRatePerHour(doses: relevant, at: date, parameters: parameters)
        let (peakMg, peakAt) = findPeak(doses: relevant, around: date, parameters: parameters)
        let clearBy = findClearBy(doses: relevant, from: date, peakAt: peakAt, parameters: parameters)
        let phase = classifyPhase(
            plasmaMg: plasmaNow,
            ratePerHour: rateNow,
            peakMg: peakMg,
            peakAt: peakAt,
            latestDose: latestDose,
            at: date,
            parameters: parameters
        )
        let curve = buildCurve(doses: relevant, around: date, clearBy: clearBy, parameters: parameters)

        return CaffeineReport(
            evaluatedAt: date,
            parameters: parameters,
            phase: phase,
            plasmaMg: plasmaNow,
            rateMgPerHour: rateNow,
            peakMg: peakMg,
            peakAt: peakAt,
            clearBy: clearBy,
            latestDoseDate: latestDose,
            curve: curve
        )
    }

    /// Finds the first timestamp at or after `max(from, peakAt)` where plasma caffeine drops to `sleepFriendlyMg`.
    public static func findClearBy(
        doses: [CaffeineDose],
        from date: Date,
        peakAt: Date?,
        parameters: CaffeineParameters = .standard
    ) -> Date? {
        guard !doses.isEmpty else { return nil }
        let start = max(date, peakAt ?? date)
        let startingLevel = plasmaConcentration(doses: doses, at: start, parameters: parameters)
        guard startingLevel > parameters.sleepFriendlyMg else { return nil }
        var cursor = start
        let limit = start.addingTimeInterval(24 * 3600)
        while cursor <= limit {
            if plasmaConcentration(doses: doses, at: cursor, parameters: parameters) <= parameters.sleepFriendlyMg {
                return cursor
            }
            cursor = cursor.addingTimeInterval(5 * 60)
        }
        return limit
    }

    /// Samples a smooth curve spanning recent history through projected sleep-friendly clearance.
    public static func buildCurve(
        doses: [CaffeineDose],
        around date: Date,
        clearBy: Date?,
        parameters: CaffeineParameters = .standard,
        stepCount: Int = 72
    ) -> [CaffeineCurvePoint] {
        guard !doses.isEmpty else { return [] }
        let sorted = doses.sorted { $0.date < $1.date }
        let earliest = sorted.first?.date ?? date
        let start = max(
            date.addingTimeInterval(-12 * 3600),
            min(date.addingTimeInterval(-6 * 3600), earliest.addingTimeInterval(-15 * 60))
        )
        let projectedEnd = (clearBy ?? date).addingTimeInterval(60 * 60)
        let end = min(date.addingTimeInterval(14 * 3600), max(date.addingTimeInterval(10 * 3600), projectedEnd))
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
        rawDates.sort()

        var sampleDates: [Date] = []
        sampleDates.reserveCapacity(rawDates.count)
        for sample in rawDates {
            if let last = sampleDates.last, sample.timeIntervalSince(last) < 60 {
                continue
            }
            sampleDates.append(sample)
        }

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
        if sinceLatest >= 0 && sinceLatest <= 15 * 60 && peakMg >= 30 {
            return .onset
        }
        if plasmaMg < parameters.minimumActiveMg && ratePerHour <= 0 {
            return .clear
        }
        if ratePerHour > 25 {
            return .onset
        }
        if let peakAt, abs(date.timeIntervalSince(peakAt)) <= 22 * 60, plasmaMg >= 40 {
            return .peak
        }
        if ratePerHour > 0 && plasmaMg >= parameters.minimumActiveMg {
            return .onset
        }
        if plasmaMg >= parameters.sleepFriendlyMg {
            return .decay
        }
        return .tail
    }

    // MARK: - Helpers

    private static func relevantDoses(
        _ doses: [CaffeineDose],
        at date: Date,
        parameters: CaffeineParameters
    ) -> [CaffeineDose] {
        doses
            .filter {
                let elapsed = date.timeIntervalSince($0.date)
                return elapsed >= 0 && elapsed <= parameters.lookbackWindow
            }
            .sorted { $0.date < $1.date }
    }

    private static func findPeak(
        doses: [CaffeineDose],
        around date: Date,
        parameters: CaffeineParameters
    ) -> (mg: Double, at: Date?) {
        let plasmaAtDate = plasmaConcentration(doses: doses, at: date, parameters: parameters)
        guard let first = doses.first?.date, let latest = doses.last?.date else {
            return (plasmaAtDate, nil)
        }

        var peakMg = plasmaAtDate
        var peakAt: Date? = date
        let scanStart = max(first, date.addingTimeInterval(-12 * 3600))
        let scanEnd = max(date.addingTimeInterval(4 * 3600), latest.addingTimeInterval(2 * 3600))

        var probeDates: [Date] = [date]
        var cursor = scanStart
        while cursor <= scanEnd {
            probeDates.append(cursor)
            cursor = cursor.addingTimeInterval(5 * 60)
        }
        let peakOffset = parameters.singleDosePeakSeconds
        for dose in doses {
            let exactPeak = dose.date.addingTimeInterval(peakOffset)
            if exactPeak >= scanStart && exactPeak <= scanEnd {
                probeDates.append(exactPeak)
            }
        }

        for probe in probeDates {
            let value = plasmaConcentration(doses: doses, at: probe, parameters: parameters)
            if value > peakMg {
                peakMg = value
                peakAt = probe
            }
        }
        return (peakMg, peakAt)
    }
}
