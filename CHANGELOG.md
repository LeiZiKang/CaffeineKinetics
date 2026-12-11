# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] — 2026-12-12

### Added
- Pure Swift 6.2 one-compartment Bateman pharmacokinetic engine (`CaffeineKinetics`) with strict concurrency (`Sendable` value types) and zero third-party dependencies.
- Configurable `CaffeineParameters` with `.standard` (5 h), `.fastMetabolizer` (3.5 h), and `.slowMetabolizer` (7 h) CYP1A2 presets.
- Multi-dose linear superposition (`plasmaConcentration`, `plasmaRatePerHour`), phase classification (`clear`, `onset`, `peak`, `decay`, `tail`), `< 50 mg` sleep-friendly `clearBy` projection, and curve sampling (`buildCurve`).
- Lightweight single-point `snapshot(doses:at:parameters:)` API built for interactive scrubbers (such as Apple Watch Digital Crown scrubbing and web sliders).
- Swift Testing unit test suite (`7` tests) and interactive bilingual GitHub Pages playground (`docs/index.html`).
