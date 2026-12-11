import Foundation

/// Pharmacokinetic phase along the one-compartment oral Bateman curve.
public enum CaffeinePhase: String, Codable, Hashable, Sendable, CaseIterable {
    /// Below `minimumActiveMg` (default 15 mg) and not rising.
    case clear
    /// Rising plasma concentration as recent dose(s) absorb into circulation.
    case onset
    /// Near maximum plasma concentration (~22 min window around peak, >= 40 mg).
    case peak
    /// Past peak and clearing along the elimination half-life while still >= `sleepFriendlyMg` (50 mg).
    case decay
    /// Below `sleepFriendlyMg` (50 mg), gently tapering toward `minimumActiveMg` (15 mg).
    case tail
}

/// One sampled point along the Bateman plasma concentration curve for charting or scrubbing.
public struct CaffeineCurvePoint: Codable, Hashable, Identifiable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let plasmaMg: Double
    public let rateMgPerHour: Double
    public let isRising: Bool

    public init(date: Date, plasmaMg: Double, rateMgPerHour: Double = 0, isRising: Bool) {
        self.date = date
        self.plasmaMg = max(plasmaMg, 0)
        self.rateMgPerHour = rateMgPerHour
        self.isRising = isRising
    }
}

/// Instantaneous evaluation at an arbitrary timestamp, designed for interactive scrubbers
/// (such as Apple Watch Digital Crown scrubbing or web sliders).
public struct CaffeineSnapshot: Hashable, Sendable {
    public let date: Date
    public let plasmaMg: Double
    public let rateMgPerHour: Double
    public let phase: CaffeinePhase
    public let sleepFriendlyMg: Double

    public var plasmaRoundedMg: Int { Int(plasmaMg.rounded()) }
    public var isActive: Bool { phase != .clear }
    public var isAboveSleepThreshold: Bool { plasmaMg >= sleepFriendlyMg }
    /// Positive when above the sleep threshold, negative when safely below it.
    public var sleepMarginMg: Double { plasmaMg - sleepFriendlyMg }

    public init(
        date: Date,
        plasmaMg: Double,
        rateMgPerHour: Double,
        phase: CaffeinePhase,
        sleepFriendlyMg: Double = CaffeineParameters.standard.sleepFriendlyMg
    ) {
        self.date = date
        self.plasmaMg = max(plasmaMg, 0)
        self.rateMgPerHour = rateMgPerHour
        self.phase = phase
        self.sleepFriendlyMg = sleepFriendlyMg
    }
}

/// Complete pharmacokinetic report evaluated at a specific reference timestamp.
public struct CaffeineReport: Hashable, Sendable {
    public let evaluatedAt: Date
    public let parameters: CaffeineParameters
    public let phase: CaffeinePhase
    public let plasmaMg: Double
    public let rateMgPerHour: Double
    public let peakMg: Double
    public let peakAt: Date?
    public let clearBy: Date?
    public let latestDoseDate: Date?
    public let curve: [CaffeineCurvePoint]

    public var plasmaRoundedMg: Int { Int(plasmaMg.rounded()) }
    public var peakRoundedMg: Int { Int(peakMg.rounded()) }
    public var isActive: Bool { phase != .clear }

    public init(
        evaluatedAt: Date,
        parameters: CaffeineParameters,
        phase: CaffeinePhase,
        plasmaMg: Double,
        rateMgPerHour: Double,
        peakMg: Double,
        peakAt: Date?,
        clearBy: Date?,
        latestDoseDate: Date?,
        curve: [CaffeineCurvePoint]
    ) {
        self.evaluatedAt = evaluatedAt
        self.parameters = parameters
        self.phase = phase
        self.plasmaMg = max(plasmaMg, 0)
        self.rateMgPerHour = rateMgPerHour
        self.peakMg = max(peakMg, 0)
        self.peakAt = peakAt
        self.clearBy = clearBy
        self.latestDoseDate = latestDoseDate
        self.curve = curve
    }
}
