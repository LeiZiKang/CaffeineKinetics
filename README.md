# CaffeineKinetics

English | [简体中文](./README.zh-CN.md) · [Interactive Playground](https://leizikang.github.io/CaffeineKinetics/) · [Scientific References](#scientific-references) · [Changelog](./CHANGELOG.md)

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

| Parameter | Default | Basis & Source |
|---|---|---|
| `absorptionRatePerHour` (`k_a`) | `4.6 h⁻¹` | Oral caffeine peak at ~47 min for a single cup ([Blanchard & Sawers, 1983](https://doi.org/10.1007/BF00613933)) |
| `halfLife` (`t½`) | `5.0 h` | Healthy non-smoking adult CYP1A2 mean, range ~3–7 h ([Nehlig, 2018](https://doi.org/10.1124/pr.117.014407)) |
| `lookbackWindow` | `30.0 h` | Six half-lives (< 2% remaining) |
| `caffeinePerGramArabica` | `8.0 mg/g` | ~67–80% extraction from ~12 mg/g roasted Arabica, ~144 mg / 18 g ([Olechno et al., 2021](https://doi.org/10.3390/foods10061208)) |
| `minimumActiveMg` | `15 mg` | Cleared floor (~half a cup of decaf) |
| `sleepFriendlyMg` | `50 mg` | Sleep-friendly cutoff driving `clearBy` ([Gardiner et al., 2023](https://doi.org/10.1016/j.smrv.2023.101764); [Drake et al., 2013](https://doi.org/10.5664/jcsm.3170)) |
| `notableActiveMg` | `80 mg` | Notable autonomic / sympathetic load ([Koenig et al., 2013](https://doi.org/10.1089/jcr.2013.0009)) |
| `highActiveMg` | `220 mg` | Heavy stacked stimulant load; daily adult reference `400 mg/day` ([U.S. FDA](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much); [EFSA, 2015](https://doi.org/10.2903/j.efsa.2015.4102)) |

### Known Limits

- **Not a medical device.** This library implements a population-average one-compartment pharmacokinetic model for personal wellness and visualization.
- Individual CYP1A2 clearance varies with genetics, smoking (~2.5–3 h), pregnancy or oral contraceptives (~8–15 h), liver health, and food/milk co-ingestion (which can shift peak time by ~5–15 minutes).
- `findClearBy` searches in 5-minute steps up to 24 hours after the peak; extremely high doses with slow half-lives cap at 24 hours.

</details>

## Scientific References

Every model constant and physiological threshold in `CaffeineKinetics` is grounded in peer-reviewed literature and food-safety guidelines:

| Parameter / Threshold | Peer-Reviewed Source |
|---|---|
| Oral absorption & bioavailability (`k_a = 4.6 h⁻¹`, ~47 min peak) | Blanchard, J., & Sawers, S. J. A. (1983). *The absolute bioavailability of caffeine in man*. European Journal of Clinical Pharmacology, 24(1), 93–98. [doi:10.1007/BF00613933](https://doi.org/10.1007/BF00613933) |
| CYP1A2 half-life (`t½ ≈ 5 h`, adult range 3–7 h) | Nehlig, A. (2018). *Interindividual Differences in Caffeine Metabolism and Factors Driving Caffeine Consumption*. Pharmacological Reviews, 70(2), 384–411. [doi:10.1124/pr.117.014407](https://doi.org/10.1124/pr.117.014407) |
| Arabica bean caffeine content & brew extraction (~8 mg/g) | Olechno, E., Puścion-Jakubik, A., Zujko, M. E., & Socha, K. (2021). *Influence of Various Factors on Caffeine Content in Coffee Brews*. Foods, 10(6), 1208. [doi:10.3390/foods10061208](https://doi.org/10.3390/foods10061208) |
| Healthy adult daily ceiling (`400 mg/day`) | U.S. FDA. [*Spilling the Beans: How Much Caffeine is Too Much?*](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much); EFSA NDA Panel (2015). *Scientific Opinion on the safety of caffeine*. EFSA Journal, 13(5), 4102. [doi:10.2903/j.efsa.2015.4102](https://doi.org/10.2903/j.efsa.2015.4102) |
| Sleep latency & deep-sleep cutoff (`50 mg` `clearBy`) | Drake, C., Roehrs, T., Shambroom, J., & Roth, T. (2013). *Caffeine Effects on Sleep Taken 0, 3, or 6 Hours before Going to Bed*. J. Clin. Sleep Med., 9(11), 1195–1200. [doi:10.5664/jcsm.3170](https://doi.org/10.5664/jcsm.3170); Gardiner, C., et al. (2023). *The effect of caffeine on subsequent sleep: A systematic review and meta-analysis*. Sleep Medicine Reviews, 69, 101764. [doi:10.1016/j.smrv.2023.101764](https://doi.org/10.1016/j.smrv.2023.101764) |
| Autonomic / HRV modulation (`≥ 80 mg` notable window) | Koenig, J., Jarczok, M. N., Kuhn, W., et al. (2013). *Impact of Caffeine on Heart Rate Variability: A Systematic Review*. Journal of Caffeine Research, 3(1), 22–37. [doi:10.1089/jcr.2013.0009](https://doi.org/10.1089/jcr.2013.0009) |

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
