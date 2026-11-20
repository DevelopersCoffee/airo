# Airo Coins: On-Device Intelligence Performance Budget

> Document ID: `COINS-AI-PERF-BUDGET-01`  
> Version: `1.0.0`  
> Effective Date: 2026-08-16  
> Milestone: Airo Coins On-Device Intelligence — Private Finance AI (Pro) (#1643)  
> Related Issues: #1644, #1645, #1646, #1647, #1653, #1654, #1630  
> Signatures: `chief-performance-officer`, `chief-qa-officer`

---

## 1. Executive Summary & Core Invariants

Airo Coins introduces privacy-first on-device intelligence for personal financial ledger management, receipt itemization, conversational expense querying, and financial digests. Because financial telemetry is zero-knowledge and executed entirely client-side without cloud offloading, on-device compute must operate under strict resource ceilings.

### Core Architecture Invariants
1. **Zero Main-Isolate Workload:** 100% of OCR parsing, JSON token decoding, GBNF grammar validation, and schema structuring execute off-main-isolate via `runOffMain()` (`packages/core_workers`) or dedicated native worker threads. Zero frame drops (jank) permitted on UI rendering threads (60 Hz / 120 Hz ProMotion).
2. **Zero Egress:** All AI operations run 100% offline in airplane mode. Network requests during intelligence routines are strictly forbidden and enforced by platform sandbox policies.
3. **Deterministic Arithmetic:** Models extract entities and structured tokens only. All financial mathematics (sums, splits, currency conversions, aggregations) are calculated deterministically code-side in Dart.
4. **Lazy Weight Loading:** AI models and runtimes are NEVER loaded at app startup. Startup latency impact of the Pro overlay is bounded at `< 50 ms`.

---

## 2. Memory & Peak RSS Ceilings per Device Tier

Inference memory consumption is constrained by tier to prevent OS low-memory kills (LMK / Jetsam):

| Device Tier | Reference Devices | System RAM | Target Peak RSS | Hard Ceiling Peak RSS | Fallback Behavior on Memory Pressure |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Tier 1: High** | Google Pixel 9 (`tokay`), iPhone 15 Pro/16, Tensor G4 / Apple A17+, Snapdragon 8 Gen 3 | 8 GB – 16 GB | $\le$ 400 MB | 600 MB | Context cache truncation, single-slot inference queue |
| **Tier 2: Mid** | iPad Air 4 (`J307AP`, A14 Bionic), iPhone 12/13/14 base, Snapdragon 7-series | 4 GB – 6 GB | $\le$ 250 MB | 400 MB | Evict scratch KV cache immediately post-turn, single-thread executor |
| **Tier 3: Entry / Constrained** | Devices with $\le$ 3 GB RAM or Android Go | $\le$ 3 GB | $\le$ 80 MB | 120 MB | **No Neural Network Weights Loaded.** Automatic silent fallback to deterministic regex parser (`DeterministicReceiptParser`), keyword search, and rule-based splitters |

### Memory Management Lifecycle
- **Context Teardown:** Inference KV cache and transient GBNF token parsing buffers are deallocated after 30 seconds of user inactivity.
- **Jetsam / LMK Protection:** Process memory listeners subscribe to OS memory warnings (`onTrimMemory` / `didReceiveMemoryWarning`). On Level 2 memory pressure, runtime model instances are unloaded to background disk cache immediately.

---

## 3. Latency & Responsiveness Targets

Latency budgets are measured end-to-end on target hardware running in Airplane Mode:

| Pipeline Surface | Metric | Target (P50) | Ceiling (P95) | User Feedback & State Transition |
| :--- | :--- | :--- | :--- | :--- |
| **Global / First Token** | Time-To-First-Token (TTFT) | $< 400\text{ ms}$ | $< 800\text{ ms}$ | Shimmer placeholder / typing pulse |
| **NL Split Entry (#1645)** | Full Structuring & Verification | $< 1.2\text{ s}$ | $< 2.5\text{ s}$ | Interactive Split Confirmation Sheet with resolved participants |
| **Receipt OCR & Itemize (#1646)** | Full Extraction & Sum Check | $< 2.2\text{ s}$ | $< 4.0\text{ s}$ | Itemized split table with auto-verified $\Sigma(\text{items}) = \text{total}$ |
| **NL Expense Search (#1647)** | DSL Parsing + Parameterized Query | $< 0.6\text{ s}$ | $< 1.5\text{ s}$ | Instant query result list with aggregated sum header |
| **Private Digest (#1653)** | Full Digest Synthesis | $< 3.0\text{ s}$ | $< 6.0\text{ s}$ | Weekly financial summary card in Vault |

If extraction exceeds P95 ceiling due to unexpected OCR token complexity or prompt length, the engine triggers the 1-reprompt corrective ladder or gracefully drops down to the offline deterministic parser.

---

## 4. Battery & Energy Consumption Budget

On-device inference must not induce noticeable battery drain or background parasitic leakage:

| Operation | Max Allowable Battery Drain | Duty Cycle & Power Optimization |
| :--- | :--- | :--- |
| **Weekly Digest Generation** | $< 0.20\%$ total battery capacity | Scheduled only during idle window, or on-demand in foreground. CPU core affinity locked to high-efficiency cores where supported. |
| **Single Receipt Itemization** | $< 0.05\%$ total battery capacity | Fast burst compute ($< 3.5\text{ s}$), followed by instantaneous NPU/GPU core power-down. |
| **Single NL Split Parse** | $< 0.02\%$ total battery capacity | Minimal token decode loop ($< 150$ tokens emitted under GBNF grammar). |
| **Idle Background Impact** | $0.00\%$ (Zero battery drain) | No background polling or resident model execution when Coins is in background. |

---

## 5. Thermal Throttle & Degradation Policy

Thermal state is monitored continuously via native OS thermal telemetry (`PowerManager` on Android, `ProcessInfo.thermalState` on iOS/iPadOS):

```mermaid
flowchart TD
    Nominal[Nominal / Light Thermal State] -->|Normal Operations| FullInference[Full On-Device Neural Engine Active]
    FullInference -->|Temperature Rise: Warning / Moderate| Throttled[Throttle: Reduce Cores & Concurrency]
    Throttled -->|Temperature Rise: Critical / Severe| Fallback[Pause LLM Inference: Deterministic Engine Only]
    Fallback -->|Temperature Drops: Nominal| FullInference
```

1. **Nominal State:** Full inference acceleration (GPU / NPU delegates enabled, full GBNF grammar constraints).
2. **Thermal Warning (Moderate):**
   - Thread priority throttled; GPU batch sizes capped.
   - Max generated token count clamped to 256 tokens.
   - Concurrency disabled; parallel parsing jobs queued sequentially.
3. **Thermal Critical (Severe / Emergency):**
   - Neural network execution paused immediately.
   - All extraction requests seamlessly degrade to `DeterministicReceiptParser` (offline regex), keyword matchers, and rule-based split engines.
   - Zero error dialogs surfaced to user; UI indicates "Fast offline mode active" in telemetry if enabled.

---

## 6. Cold Start & Pro Overlay Lazy Loading

Airo Coins is packaged with the Pro intelligence overlay. To preserve the instant-launch experience:
- **Baseline Startup Invariant:** Coins flavor cold start latency must not increase by more than $50\text{ ms}$ compared to standard Coins flavor.
- **Model Loading Policy:** Model weights, runtime engine bindings, and GBNF grammar compilers are **never** loaded during `main()` or initial widget build.
- **Lazy Initialization:** Runtimes are lazily loaded on first explicit interaction with an intelligence feature (e.g., tap on "Scan Receipt" or focus in NL Split input field).
- **Background Worker Pre-warming:** When a user enters the Expense Entry journey, the background worker isolate is spawned asynchronously without blocking UI frames.

---

## 7. Storage Footprint & Eviction Policy via Mind Model Manager (#1630)

Storage allocation on flash memory (especially on 128 GB tier devices with low free space) adheres to strict lifecycle rules:

- **Model Weight Footprint:** Model packages are 4-bit quantized (Q4_K_M / AWQ / native Apple Foundation Model frameworks). Weight footprint is capped at $\le 1.8\text{ GB}$ (0 GB additional footprint when utilizing pre-installed OS Foundation Models).
- **Low-Storage Guardrails:**
  - $\mathbf{Free\ Space} > 4\text{ GB}$: Standard operation. Model weights and tokenizer assets cached in persistent application support directory.
  - $2\text{ GB} < \mathbf{Free\ Space} \le 4\text{ GB}$: Inference scratch buffers and intermediate OCR dumps are purged immediately after each turn.
  - $\mathbf{Free\ Space} < 1.5\text{ GB}$: Critical storage condition. The Mind model manager (#1630) marks downloaded weights evictable. If purged by OS, Coins AI degrades to deterministic offline regex parsers rather than downloading or failing.

---

## 8. Frame Timing & Main-Isolate Jank Invariant

| Metric | Target | Hard Limit | Verification Tooling |
| :--- | :--- | :--- | :--- |
| **UI Frame Duration during Inference** | $< 8.3\text{ ms}$ (120 Hz) / $< 16.6\text{ ms}$ (60 Hz) | $< 33.3\text{ ms}$ | Flutter Frame Timing Listener / ADB `gfxinfo` |
| **Dropped Frames during OCR Parse** | 0 dropped frames | $\le 1$ frame hitch | Android Systrace / iOS Instruments Core Animation |
| **Isolate Boundary** | 100% off-main isolate | 0 bytes parsed on main | `packages/core_workers` contract validation |

---

## 9. Signatures & Milestone Sign-Off

The performance budget defined herein has been reviewed and verified against benchmark test data from physical hardware (Pixel 9 and iPad Air 4).

- **Chief Performance Officer:** `Signed: chief-performance-officer` (2026-08-16)
- **Chief QA Officer:** `Signed: chief-qa-officer` (2026-08-16)
- **Status:** APPROVED & ENFORCED FOR FEATURE GA
