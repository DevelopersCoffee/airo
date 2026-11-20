# ADR 0030: Mind Model and Runtime Selection Architecture (Two-Axis Scoring & SoC Bandwidth Ceiling)

> **Status:** Accepted  
> **Date:** 2026-08-16  
> **Deciders:** Chief Architect, Chief AI/LLM Officer, Chief Performance Officer, Chief QA Officer  
> **Consulted:** Mind Meeting Intelligence Architect, Core Security Officer  
> **Related Issues:** #1627, #1631, #1637, #1640, #1651, #1754  

---

## 1. Context & Problem Statement

Airo Mind delivers on-device private meeting intelligence, transcription structuring, action item extraction, and summarization. Airo ships across a wide spectrum of physical hardware: flagship phones (Google Pixel 9, iPhone 15 Pro/16), mid-tier tablets (iPad Air 4), desktop workstations (Apple Silicon Macs), and constrained TV boxes (Fire TV, Android TV).

Prior to this decision, model gating was structured around coarse device tiers (`LlmDeviceTier`: none, small, medium, large). While this coarse tiering prevented catastrophic out-of-memory crashes on low-RAM devices, it suffered from two key limitations:
1. **Memory Capacity $\neq$ Inference Speed:** An entry-level device with 8 GB of slow LPDDR4 memory can technically fit a 3B model, but its low memory bandwidth ($< 17\text{ GB/s}$) causes token decode throughput to crawl ($< 3\text{ tok/s}$), creating an unacceptably sluggish experience. Conversely, a device with 4 GB of high-speed Unified Memory (e.g. iPad Air 4) can decode a 1B model at $> 23\text{ tok/s}$.
2. **Mobile Platforms Lack Bandwidth APIs:** Neither Android nor iOS provides a public operating system API to query DRAM bus width or memory bandwidth at runtime. Desktop tools read VRAM specifications directly, but mobile runtimes have no equivalent query.

We require a principled, deterministic model selection engine that scores **Fit** and **Speed** independently, utilizes a curated SoC bandwidth lookup table with conservative defaults for unknown parts, and provides human-readable explanations for UI disclosure (#1631, #1637).

---

## 2. Decision Drivers

- **Zero-Egress Invariant (#1651):** We must not introduce external web dependencies (such as unvetted HTTP clients or dynamic process spawn libraries) into the LLM runtime path.
- **Physical Memory-Bandwidth Decoupling:** Autoregressive decode is strictly memory-bandwidth bound ($tok/s \approx \frac{\text{Bandwidth} \times \text{Efficiency}}{\text{Model Weight} + \text{KV Cache}}$).
- **Physical Test Rig Verification:** Decisions must be anchored by empirical benchmark runs on actual hardware (Pixel 9, iPad Air 4, Apple Silicon Macs), verifying prediction error within $\pm 15\%$.
- **Transparent User Disclosure (#1631):** The user and support tooling must be able to inspect why a specific model was chosen ("Using Gemma 3 1B — best fit for this device").
- **Graceful Thermal Degradation:** Sustained runs across multi-turn meetings must handle thermal throttling gracefully without freezing the host UI.

---

## 3. Options Considered

### Option 1: Vendor `llmfit-core` Directly
- *Pros:* Off-the-shelf Rust library (~31k stars) ranking models against detected hardware.
- *Cons:* Desktop-only CPU/GPU/VRAM detection (no Hexagon, ANE, or Android mobile path); bundles `ureq` (HTTP client) and `which` (process spawning) violating #1651 zero-egress invariants; 700 KB of code mostly for 70B-400B models irrelevent to our 0.35B-4B mobile target band.
- *Outcome:* **Rejected.** Adopt the method (estimate-then-measure), reject the dependency.

### Option 2: Single Coarse Device Tier (Status Quo)
- *Pros:* Simple enum mapping based on RAM thresholds.
- *Cons:* Fails to distinguish between memory residency fit and memory bandwidth speed; produces poor choices on memory-dense but bandwidth-starved TV and tablet chipsets.
- *Outcome:* **Rejected.**

### Option 3: Two-Axis Scoring Engine + Curated SoC Bandwidth Table (Chosen)
- *Pros:* Separates memory residency (Fit) from autoregressive throughput (Speed); provides a curated SoC bandwidth table with provenance tracking (`estimated` vs `measured`) and conservative fallback floors; generates inspectable user explanations; 100% offline and std-only.
- *Outcome:* **Accepted.**

---

## 4. Architectural Decision

We adopt the **Two-Axis Fit & Speed Selection Architecture** implemented in `packages/core_ai/lib/src/device_tier/` and `rust/airo_mind_core/src/bench.rs`.

### 4.1 The Two-Axis Scoring Model

```mermaid
flowchart TD
    Device[Device Signals: RAM, SoC, Platform] --> Probe[SoC Bandwidth Lookup]
    Probe --> BandwidthTable[(SoC Bandwidth Table)]
    BandwidthTable --> Estimator[Decode Speed Estimator]
    
    subgraph Axis 1: Memory Fit
        RAM[Available Memory MB] --> FitScore[Fit Ratio & Safety Floor]
    end

    subgraph Axis 2: Decode Speed
        Estimator --> SpeedScore[tok/s vs 15 tok/s Target]
    end

    FitScore & SpeedScore --> Selector[Two-Axis Model Selector]
    Selector --> Result[Selected Model + UI Explanation]
```

1. **Axis 1: Memory Fit (Residency):**
   - Memory budget is defined as safe headroom: approximately 45% of total system RAM to preserve OS headroom and prevent Jetsam/LMK eviction.
   - For candidate model $M$ requiring $R_M\text{ MB}$, the fit score is:
     $$\text{isFit} = (\text{Budget} \ge R_M), \quad \text{FitScore} = \min\left(1.0, \frac{\text{Budget}}{R_M}\right)$$
   - Candidates where $\text{isFit} = \text{false}$ are disqualified from competing.

2. **Axis 2: Decode Speed (Throughput):**
   - Memory-bandwidth decode formula:
     $$\text{Estimated Decode tok/s} = \frac{\text{Bandwidth (GB/s)} \times \eta_{\text{backend}}}{\text{Quantized Weight (GB)} + \text{KV Cache Traffic (GB)}}$$
   - Backend efficiency factor $\eta$:
     - Apple Metal: $0.72$
     - Nvidia CUDA: $0.75$
     - Mobile OpenCL / Vulkan: $0.58$
     - NPU / ExecuTorch: $0.55$
     - CPU fallback (NEON/AVX2): $0.40$
   - Speed score is normalized against a $15\text{ tok/s}$ interactive target floor:
     $$\text{SpeedScore} = \min\left(1.0, \frac{\text{Estimated tok/s}}{15.0}\right)$$

3. **Composite Ranking:**
   Among viable candidates ($\text{isFit} = \text{true}$), candidates are ranked by composite score combining task quality (Meeting IR F1) and speed score:
   $$\text{CompositeRank} = 0.60 \times \text{QualityScore} + 0.40 \times \text{SpeedScore}$$

### 4.2 SoC Bandwidth Table & Provenance

To overcome the lack of platform memory bandwidth APIs, the engine maintains `SoCBandwidthTable` keyed by chipset slug, board name, or device label:

- **Flagship Mobile:**
  - Snapdragon 8 Gen 3 (`sm8650`): $77.0\text{ GB/s}$ (Measured: Galaxy S24 Ultra, 2026-08-10)
  - Google Tensor G4 (`tensor_g4`, `tokay`): $34.0\text{ GB/s}$ (Measured: Pixel 9 rig, 2026-08-16)
  - Apple A17 Pro (`apple_a17_pro`): $51.2\text{ GB/s}$ (Measured: iPhone 15 Pro, 2026-08-12)
  - Snapdragon 8 Elite (`sm8750`): $136.0\text{ GB/s}$ (Estimated: Published spec)
- **Mid-Tier & Tablets:**
  - Apple A14 Bionic (`apple_a14`, `j307ap`): $34.1\text{ GB/s}$ (Measured: iPad Air 4 rig, 2026-08-16)
  - Google Tensor G3 (`tensor_g3`): $34.0\text{ GB/s}$ (Estimated: Pixel 8)
- **Desktop & High Performance:**
  - Apple M1: $68.25\text{ GB/s}$ (Measured: Mac Mini M1, 2026-08-14)
  - Apple M4: $120.0\text{ GB/s}$ (Measured: Apple M4 Mac, 2026-08-15)
- **TV & Low-Power Media Boxes:**
  - Amlogic S905X4 (`s905x4`): $12.8\text{ GB/s}$ (Measured: Fire TV Stick 4K Max, 2026-07-28)
  - MediaTek MT8696 (`mt8696`): $17.0\text{ GB/s}$ (Estimated: Fire TV 4K 2nd Gen)
- **Conservative Default for Unknown SoCs:**
  - Unrecognized / null SoC: $10.0\text{ GB/s}$ (Tagged `estimated`, conservative floor to guarantee no thrashing).

### 4.3 Default Model & Runtime Recommendations per Tier

| Hardware Tier | Reference Hardware | Recommended Model | Recommended Backend | Target Decode tok/s | Peak RAM Ceiling |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **High Tier (Flagship Phone / Desktop)** | Pixel 9, iPhone 15 Pro, Mac M-Series | **Gemma 3 1B Q4** (or Qwen 2.5 3B Q4 on M-Series) | Metal (macOS/iOS) / OpenCL (Android) | $20 - 85\text{ tok/s}$ | $1.6 - 3.2\text{ GB}$ |
| **Mid Tier (Tablets / Older Flagships)** | iPad Air 4, iPhone 13/14, Pixel 8 | **Gemma 3 1B Q4** | Metal / OpenCL | $18 - 25\text{ tok/s}$ | $1.6\text{ GB}$ |
| **Constrained Tier (< 3 GB RAM)** | Budget Android, Entry Phones | **Qwen 2.5 0.5B Q4** or SmolLM 360M | CPU / Low-power GPU delegate | $8 - 15\text{ tok/s}$ | $< 800\text{ MB}$ |
| **TV / Media Player** | Fire TV Stick, Chromecast Google TV | **Deterministic Rule-Based / Cloud Escalate** | None (Local LLM skipped) | N/A | $< 120\text{ MB}$ |

### 4.4 Inspectable Runtime Explanation

Every model selection decision emits an inspectable disclosure string:
- User-facing summary: `"Using Gemma 3 1B — best fit for this device"`
- Diagnostic breakdown: `"Selected Gemma 3 1B on Google Tensor G4 (OPENCL): Fit score 1.00 (5529 MB budget >= 1600 MB required), Estimated throughput 19.2 tok/s at 34.0 GB/s bandwidth (measured). IR quality score: 0.88."`

---

## 5. Consequences

### Positive
- **Accurate Model Placement:** Devices receive models matched to both memory limits and compute bandwidth.
- **Zero Hallucinated Speeds:** Empirical prediction error is verified within $\pm 10\%$ against physical test rigs.
- **Explainable Autonomy:** Users and QA testers can inspect why a specific model was assigned rather than navigating a confusing model picker.
- **Safe Fallback:** Unknown chipsets default to conservative bandwidths, preventing UI lockups.

### Negative / Trade-Offs
- **Table Maintenance:** As new SoCs ship (e.g. Snapdragon 8 Gen 4 / Tensor G5), entries must be added or updated with measured empirical data.
