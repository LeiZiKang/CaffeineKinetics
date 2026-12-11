import Foundation

/// A single oral caffeine intake event expressed in milligrams of extracted caffeine.
public struct CaffeineDose: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var caffeineMg: Double

    public init(id: UUID = UUID(), date: Date, caffeineMg: Double) {
        self.id = id
        self.date = date
        self.caffeineMg = max(caffeineMg, 0)
    }

    /// Creates a dose from roasted coffee bean weight using `caffeinePerGram` (default 8 mg/g for Arabica).
    public init(
        id: UUID = UUID(),
        date: Date,
        beanGrams: Double,
        caffeinePerGram: Double = CaffeineParameters.standard.caffeinePerGramArabica
    ) {
        self.id = id
        self.date = date
        self.caffeineMg = max(beanGrams, 0) * max(caffeinePerGram, 0)
    }
}
