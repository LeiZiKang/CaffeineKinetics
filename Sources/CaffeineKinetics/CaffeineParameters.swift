import Foundation

/// Transparent pharmacokinetic constants for the one-compartment oral Bateman caffeine model.
public struct CaffeineParameters: Codable, Hashable, Sendable {
    /// First-order oral absorption rate constant `k_a` (h^-1).
    /// Default `4.6 /h` places a single-dose plasma peak at ~47 minutes.
    public var absorptionRatePerHour: Double
    /// Plasma elimination half-life in seconds. Default is 5 hours (CYP1A2 healthy adult mean).
    public var halfLife: TimeInterval
    /// Lookback horizon beyond which prior doses contribute < 2% (default 30 hours = 6 half-lives).
    public var lookbackWindow: TimeInterval
    /// Extracted caffeine per gram of roasted Arabica beans (default 8 mg/g -> 144 mg per 18 g).
    public var caffeinePerGramArabica: Double
    /// Floor below which plasma caffeine is treated as cleared (default 15 mg, ~half a decaf cup).
    public var minimumActiveMg: Double
    /// Sleep-friendly threshold used to project `clearBy` (default 50 mg).
    public var sleepFriendlyMg: Double
    /// Notable sympathetic / autonomic threshold (default 80 mg).
    public var notableActiveMg: Double
    /// Heavy active stimulant load threshold (default 220 mg).
    public var highActiveMg: Double
    /// Daily intake reference ceiling for healthy adults (default 400 mg, FDA/EFSA).
    public var dailyReferenceMg: Double

    public init(
        absorptionRatePerHour: Double = 4.6,
        halfLife: TimeInterval = 5 * 3600,
        lookbackWindow: TimeInterval = 30 * 3600,
        caffeinePerGramArabica: Double = 8.0,
        minimumActiveMg: Double = 15.0,
        sleepFriendlyMg: Double = 50.0,
        notableActiveMg: Double = 80.0,
        highActiveMg: Double = 220.0,
        dailyReferenceMg: Double = 400.0
    ) {
        self.absorptionRatePerHour = max(absorptionRatePerHour, 0.25)
        self.halfLife = max(halfLife, 1800)
        self.lookbackWindow = max(lookbackWindow, self.halfLife * 4)
        self.caffeinePerGramArabica = max(caffeinePerGramArabica, 0.1)
        self.minimumActiveMg = max(minimumActiveMg, 0)
        self.sleepFriendlyMg = max(sleepFriendlyMg, self.minimumActiveMg)
        self.notableActiveMg = max(notableActiveMg, self.sleepFriendlyMg)
        self.highActiveMg = max(highActiveMg, self.notableActiveMg)
        self.dailyReferenceMg = max(dailyReferenceMg, 1)
    }

    /// Standard healthy non-smoking adult baseline (5-hour elimination half-life, ~47 min peak).
    public static let standard = CaffeineParameters()

    /// Faster CYP1A2 metabolism preset (3.5-hour half-life).
    public static let fastMetabolizer = CaffeineParameters(halfLife: 3.5 * 3600, lookbackWindow: 24 * 3600)

    /// Slower CYP1A2 metabolism preset (7-hour half-life).
    public static let slowMetabolizer = CaffeineParameters(halfLife: 7.0 * 3600, lookbackWindow: 42 * 3600)

    /// First-order elimination rate constant `k_e = ln(2) / t_half` (h^-1).
    public var eliminationRatePerHour: Double {
        log(2.0) / (halfLife / 3600.0)
    }

    /// Bateman normalization coefficient `k_a / (k_a - k_e)`.
    /// Clamps away from the degenerate `k_a == k_e` singularity.
    public var batemanScale: Double {
        let ka = effectiveAbsorptionRatePerHour
        let ke = eliminationRatePerHour
        return ka / (ka - ke)
    }

    /// Single-dose time-to-peak `t_peak = ln(k_a / k_e) / (k_a - k_e)` in seconds.
    public var singleDosePeakSeconds: TimeInterval {
        let ka = effectiveAbsorptionRatePerHour
        let ke = eliminationRatePerHour
        return (log(ka / ke) / (ka - ke)) * 3600.0
    }

    /// Guarantees `k_a > k_e` for a physically valid oral absorption model.
    var effectiveAbsorptionRatePerHour: Double {
        let ke = eliminationRatePerHour
        return max(absorptionRatePerHour, ke + 0.05)
    }
}
