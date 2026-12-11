# CaffeineKinetics

English | [简体中文](./README.zh-CN.md) · [Interactive Playground](https://leizikang.github.io/CaffeineKinetics/) · [Changelog](./CHANGELOG.md)

**A zero-dependency Swift 6.2 library for modeling caffeine absorption, multi-dose superposition, and half-life elimination with the one-compartment Bateman equation.**

> Try the live curve scrubber in your browser: **[leizikang.github.io/CaffeineKinetics](https://leizikang.github.io/CaffeineKinetics/)**

![CaffeineKinetics Bateman curve overview](./assets/readme-hero.svg)

## Features

- **Real oral absorption (Bateman equation)** — models rising plasma concentration (`k_a = 4.6 h⁻¹`, single-cup peak around 47 minutes) instead of assuming instant `t = 0` absorption.
- **Linear multi-dose superposition** — sums arbitrary cups across a configurable lookback window (default 30 hours, 6 half-lives) without double counting.
- **Individual CYP1A2 half-life presets** — ships with `.standard` (5 h), `.fastMetabolizer` (3.5 h), `.slowMetabolizer` (7 h), or any custom `CaffeineParameters`.
- **Single-point scrubber snapshots** — `CaffeineKinetics.snapshot(doses:at:)` evaluates exact `mg`, `mg/h` slope, phase, and `< 50 mg` sleep margin for Digital Crown scrubbers and sliders.
- **Sleep-friendly clearance projection** — computes `clearBy` when plasma caffeine crosses below `50 mg` (or your custom threshold), and clears sub-`15 mg` carryover noise.
- **Pure Swift 6.2 & zero dependencies** — `Foundation` only, strict concurrency (`Sendable` value types), works on iOS 26+, watchOS 26+, and macOS 26+.

| Pharmacokinetic Phases | Instantaneous Scrubbing |
|---|---|
| `clear` (< 15 mg) → `onset` (absorbing) → `peak` (~47 min) → `decay` (≥ 50 mg) → `tail` (15–50 mg) | Query `snapshot(doses:at:)` at any past or future `Date` to drive watchOS Digital Crown or SVG charts |

## Architecture

```mermaid
flowchart LR
    Doses["[CaffeineDose]\n(date, caffeineMg / beanGrams)"] --> Engine["CaffeineKinetics\nBateman Superposition"]
    Params["CaffeineParameters\n(k_a, halfLife, thresholds)"] --> Engine
    Engine --> Report["CaffeineReport\nphase · peakAt · clearBy · curve"]
    Engine --> Snap["CaffeineSnapshot\nplasmaMg · rateMgPerHour · sleepMarginMg"]
```

## Quick Start

Add `CaffeineKinetics` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/LeiZiKang/CaffeineKinetics.git", from: "1.0.0")
]
```

Evaluate a day of coffee in pure Swift:

```swift
import Foundation
import CaffeineKinetics

let now = Date()
let doses = [
    CaffeineDose(date: now.addingTimeInterval(-5 * 3600), beanGrams: 18), // ~144 mg
    CaffeineDose(date: now.addingTimeInterval(-45 * 60), beanGrams: 18)   // ~144 mg
]

// Full report with peak, < 50 mg sleep cutoff, and sampled curve
let report = CaffeineKinetics.evaluate(doses: doses, at: now)
print("Active: ~\(report.plasmaRoundedMg) mg (\(report.phase.rawValue))")
print("Rate: \(Int(report.rateMgPerHour.rounded())) mg/h")
print("Below 50 mg by: \(report.clearBy?.formatted(date: .omitted, time: .shortened) ?? "Now")")

// Lightweight single-point query (e.g. Digital Crown / chart scrubber)
let inThreeHours = CaffeineKinetics.snapshot(doses: doses, at: now.addingTimeInterval(3 * 3600))
print("In 3h: ~\(inThreeHours.plasmaRoundedMg) mg, above 50 mg: \(inThreeHours.isAboveSleepThreshold)")
```

### Core API

| API | Returns | Purpose |
|---|---|---|
| `CaffeineKinetics.evaluate(doses:at:parameters:)` | `CaffeineReport` | Current plasma mg, rate, phase, peak, `clearBy`, and chart curve |
| `CaffeineKinetics.snapshot(doses:at:parameters:)` | `CaffeineSnapshot` | Fast single-timestamp lookup for interactive scrubbers |
| `CaffeineKinetics.plasmaConcentration(doses:at:parameters:)` | `Double` | Superposed Bateman plasma concentration `C(t)` in mg |
| `CaffeineKinetics.plasmaRatePerHour(doses:at:parameters:)` | `Double` | Derivative `dC/dt` in mg/hour |
| `CaffeineKinetics.findClearBy(doses:from:peakAt:parameters:)` | `Date?` | First timestamp after peak where `C(t) <= sleepFriendlyMg` |

<details>
<summary>Model constants, thresholds &amp; known limits</summary>

### Default Parameters (`CaffeineParameters.standard`)

| Parameter | Default | Basis |
|---|---|---|
| `absorptionRatePerHour` (`k_a`) | `4.6 h⁻¹` | Oral caffeine peak at ~47 min for a single cup |
| `halfLife` (`t½`) | `5.0 h` | Healthy non-smoking adult CYP1A2 mean (range ~3–7 h) |
| `lookbackWindow` | `30.0 h` | Six half-lives (< 2% remaining) |
| `caffeinePerGramArabica` | `8.0 mg/g` | ~67–80% extraction from ~12 mg/g roasted Arabica (~144 mg / 18 g) |
| `minimumActiveMg` | `15 mg` | Cleared floor (~half a cup of decaf) |
| `sleepFriendlyMg` | `50 mg` | Sleep-friendly cutoff driving `clearBy` |
| `notableActiveMg` | `80 mg` | Notable autonomic / sympathetic load |
| `highActiveMg` | `220 mg` | Heavy stacked stimulant load |

### Known Limits

- **Not a medical device.** This library implements a population-average one-compartment pharmacokinetic model for personal wellness and visualization.
- Individual CYP1A2 clearance varies with genetics, smoking (~2.5–3 h), pregnancy or oral contraceptives (~8–15 h), liver health, and food/milk co-ingestion (which can shift peak time by ~5–15 minutes).
- `findClearBy` searches in 5-minute steps up to 24 hours after the peak; extremely high doses with slow half-lives cap at 24 hours.

</details>

## Verification

Run the Swift Testing suite locally:

```bash
swift test
```

## Changelog & Update Cadence

See [CHANGELOG.md](./CHANGELOG.md) for release notes.

![Update Cadence](./assets/changelog-activity.svg)

## License

MIT — see [LICENSE](./LICENSE).
