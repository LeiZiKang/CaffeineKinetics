# CaffeineKinetics

[English](./README.md) | 简体中文 · [交互式曲线实验室](https://leizikang.github.io/CaffeineKinetics/) · [科学文献与标准来源](#科学文献与标准来源) · [更新日志](./CHANGELOG.md)

**零依赖 Swift 6.2 咖啡因药代动力学计算库：基于单室口服 Bateman 方程，透明计算吸收达峰、多杯叠加与半衰期衰减。**

> 在浏览器里直接拖动时间轴试算曲线：**[leizikang.github.io/CaffeineKinetics](https://leizikang.github.io/CaffeineKinetics/)**

![CaffeineKinetics Bateman 曲线总览](./assets/readme-hero.svg)

## 核心特性

- **真实口服吸收曲线（Bateman 方程）** — 模拟 `k_a = 4.6 h⁻¹`（单杯约 47 分钟达峰）的爬坡过程，而非不真实的 `t = 0` 瞬间满值。
- **多杯线性叠加** — 自动叠加回溯窗口内（默认 30 小时，6 个半衰期）的每一杯咖啡，准确还原续杯叠加峰值。
- **个体 CYP1A2 半衰期预设** — 内置 `.standard`（5 小时）、`.fastMetabolizer`（3.5 小时）、`.slowMetabolizer`（7 小时）以及完全自定义的 `CaffeineParameters`。
- **单点游标快照 API** — `CaffeineKinetics.snapshot(doses:at:)` 专为 Apple Watch 表冠滑动与网页时间轴拖动打造，直接返回任意时刻的 `mg`、速率 `mg/h`、阶段与距 `50 mg` 睡眠线差值。
- **睡眠安全线预测与底噪清零** — 计算降至 `50 mg` 以下的 `clearBy` 时刻，并将 `< 15 mg`（约半杯低因咖啡）的微量长尾清零。
- **纯 Swift 6.2 · 零第三方依赖** — 仅依赖 `Foundation`，全值类型严格并发（`Sendable`），支持 iOS 26+、watchOS 26+ 与 macOS 26+。

| 代谢阶段 | 实时时间轴游标 |
|---|---|
| `clear`（< 15 mg）→ `onset`（起效吸收）→ `peak`（~47 min 达峰）→ `decay`（≥ 50 mg 衰减）→ `tail`（15–50 mg 尾段） | 对任意过去或未来 `Date` 调用 `snapshot(doses:at:)`，驱动手表表冠或交互式 SVG 图表 |

## 架构概览

```mermaid
flowchart LR
    Doses["[CaffeineDose]\n(饮用时间 · 咖啡因 mg / 豆重 g)"] --> Engine["CaffeineKinetics\nBateman 叠加计算引擎"]
    Params["CaffeineParameters\n(k_a · 半衰期 · 阈值)"] --> Engine
    Engine --> Report["CaffeineReport\n阶段 · 峰值 · clearBy · 采样曲线"]
    Engine --> Snap["CaffeineSnapshot\n血浆 mg · 变化速率 · 睡眠线余量"]
```

## 快速开始

在 `Package.swift` 中添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/LeiZiKang/CaffeineKinetics.git", from: "1.0.0")
]
```

在纯 Swift 中计算咖啡因曲线：

```swift
import Foundation
import CaffeineKinetics

let now = Date()
let doses = [
    CaffeineDose(date: now.addingTimeInterval(-5 * 3600), beanGrams: 18), // 约 144 mg
    CaffeineDose(date: now.addingTimeInterval(-45 * 60), beanGrams: 18)   // 约 144 mg
]

// 完整报告：当前浓度、变化速率、阶段、峰值、降至 50 mg 时间与绘图曲线
let report = CaffeineKinetics.evaluate(doses: doses, at: now)
print("当前活跃: ~\(report.plasmaRoundedMg) mg (\(report.phase.rawValue))")
print("变化速率: \(Int(report.rateMgPerHour.rounded())) mg/h")
print("降至 50 mg 以下: \(report.clearBy?.formatted(date: .omitted, time: .shortened) ?? "已低于阈值")")

// 轻量单点快照（适合 Apple Watch 表冠滑动或图表拖动）
let inThreeHours = CaffeineKinetics.snapshot(doses: doses, at: now.addingTimeInterval(3 * 3600))
print("3 小时后: ~\(inThreeHours.plasmaRoundedMg) mg，高于 50 mg: \(inThreeHours.isAboveSleepThreshold)")
```

### 核心 API

| 接口 | 返回类型 | 用途 |
|---|---|---|
| `CaffeineKinetics.evaluate(doses:at:parameters:)` | `CaffeineReport` | 当前血浆 mg、速率、阶段、峰值、`clearBy` 与曲线点集 |
| `CaffeineKinetics.snapshot(doses:at:parameters:)` | `CaffeineSnapshot` | 任意时刻轻量快照，供表冠或滑块高频查询 |
| `CaffeineKinetics.plasmaConcentration(doses:at:parameters:)` | `Double` | 多杯叠加后的 Bateman 血浆浓度 `C(t)`（mg） |
| `CaffeineKinetics.plasmaRatePerHour(doses:at:parameters:)` | `Double` | 瞬时变化率 `dC/dt`（mg/小时） |
| `CaffeineKinetics.findClearBy(doses:from:peakAt:parameters:)` | `Date?` | 峰值后首次降至 `sleepFriendlyMg` 以下的时刻 |

<details>
<summary>默认参数、生理阈值与已知边界</summary>

### 默认参数（`CaffeineParameters.standard`）

| 参数 | 默认值 | 依据与来源 |
|---|---|---|
| `absorptionRatePerHour`（`k_a`） | `4.6 h⁻¹` | 单杯口服约 47 分钟达峰（[Blanchard & Sawers, 1983](https://doi.org/10.1007/BF00613933)） |
| `halfLife`（`t½`） | `5.0 h` | 健康不吸烟成人 CYP1A2 平均半衰期，个体约 3–7 h（[Nehlig, 2018](https://doi.org/10.1124/pr.117.014407)） |
| `lookbackWindow` | `30.0 h` | 6 个半衰期（剩余 < 2%） |
| `caffeinePerGramArabica` | `8.0 mg/g` | 烘焙阿拉比卡豆萃取率 ~67–80%，18 g 约 144 mg（[Olechno et al., 2021](https://doi.org/10.3390/foods10061208)） |
| `minimumActiveMg` | `15 mg` | 清零底噪线（约半杯低因咖啡） |
| `sleepFriendlyMg` | `50 mg` | 睡眠友好线，用于计算 `clearBy`（[Gardiner et al., 2023](https://doi.org/10.1016/j.smrv.2023.101764)；[Drake et al., 2013](https://doi.org/10.5664/jcsm.3170)） |
| `notableActiveMg` | `80 mg` | 交感神经/HRV 明显受影响阈值（[Koenig et al., 2013](https://doi.org/10.1089/jcr.2013.0009)） |
| `highActiveMg` | `220 mg` | 高负荷叠加阈值；健康成人日参考上限 `400 mg/天`（[U.S. FDA 官方指南](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much)；[EFSA, 2015](https://doi.org/10.2903/j.efsa.2015.4102)） |

### 已知边界

- **非医疗器械**：本库实现的是人群均值单室药代动力学模型，仅用于健康科普与可视化。
- 个体 CYP1A2 代谢受基因、吸烟（~2.5–3 h）、孕期或口服避孕药（~8–15 h）、肝功能及食物/牛奶同服（达峰略延后 5–15 分钟）影响。
- `findClearBy` 以 5 分钟步长向峰值后最多搜索 24 小时。

</details>

## 科学文献与标准来源

`CaffeineKinetics` 的每一项计算常数与生理阈值均对应同行评审文献或权威食品安全指南：

| 参数 / 衡量标准 | 同行评审文献 / 权威来源 |
|---|---|
| 口服吸收达峰与生物利用度（`k_a = 4.6 h⁻¹`，约 47 min 达峰） | Blanchard & Sawers (1983). *The absolute bioavailability of caffeine in man*. Eur. J. Clin. Pharmacol., 24(1), 93–98. [doi:10.1007/BF00613933](https://doi.org/10.1007/BF00613933) |
| CYP1A2 半衰期（`t½ ≈ 5 h`，健康成人 3–7 h 个体范围） | Nehlig (2018). *Interindividual Differences in Caffeine Metabolism and Factors Driving Caffeine Consumption*. Pharmacological Reviews, 70(2), 384–411. [doi:10.1124/pr.117.014407](https://doi.org/10.1124/pr.117.014407) |
| 阿拉比卡豆咖啡因含量与冲煮萃取率（~8 mg/g） | Olechno et al. (2021). *Influence of Various Factors on Caffeine Content in Coffee Brews*. Foods, 10(6), 1208. [doi:10.3390/foods10061208](https://doi.org/10.3390/foods10061208) |
| 健康成人每日参考上限（`400 mg/天`） | U.S. FDA. [*Spilling the Beans: How Much Caffeine is Too Much?*](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much)；EFSA NDA Panel (2015). *Scientific Opinion on the safety of caffeine*. EFSA Journal, 13(5), 4102. [doi:10.2903/j.efsa.2015.4102](https://doi.org/10.2903/j.efsa.2015.4102) |
| 睡前代谢与 `50 mg` 睡眠安全线（`clearBy`） | Drake et al. (2013). *Caffeine Effects on Sleep Taken 0, 3, or 6 Hours before Going to Bed*. J. Clin. Sleep Med., 9(11), 1195–1200. [doi:10.5664/jcsm.3170](https://doi.org/10.5664/jcsm.3170)；Gardiner et al. (2023). *The effect of caffeine on subsequent sleep: A systematic review and meta-analysis*. Sleep Medicine Reviews, 69, 101764. [doi:10.1016/j.smrv.2023.101764](https://doi.org/10.1016/j.smrv.2023.101764) |
| 自主神经与 HRV 影响（`≥ 80 mg` 明显区间） | Koenig et al. (2013). *Impact of Caffeine on Heart Rate Variability: A Systematic Review*. J. Caffeine Research, 3(1), 22–37. [doi:10.1089/jcr.2013.0009](https://doi.org/10.1089/jcr.2013.0009) |

## 本地验证

```bash
swift test
```

## 更新日志与提交节奏

详细记录见 [CHANGELOG.md](./CHANGELOG.md)。

![更新节奏](./assets/changelog-activity.svg)

## 开源许可

MIT 协议 — 详见 [LICENSE](./LICENSE)。
