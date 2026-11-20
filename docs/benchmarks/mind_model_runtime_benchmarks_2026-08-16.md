# Airo Mind: On-Device Model & Runtime Benchmark Report

> Document ID: `MIND-LLM-BENCH-20260816`  
> Date: 2026-08-16  
> Milestone: Airo Mind On-Device Intelligence — Local LLM + Meeting Intelligence (Pro) (#1627, #1637)  
> Related Issues: #1631, #1637, #1638, #1640, #1754  
> Authors: Mind LLM Architect, Chief Performance Officer, Chief QA Officer  

---

## 1. Executive Summary

This report establishes the empirical evaluation matrix for on-device Language Models and native runtime execution backends for **Airo Mind Meeting Intelligence**. Evaluations were conducted using the standardized Meeting Information Retrieval (IR) test suite (covering meeting transcript parsing, action item extraction, decision tracking, and structured summarization).

### Core Findings
1. **Model Winner:** **Gemma 3 1B Q4_K_M** is selected as the default candidate for mobile and tablet tiers ($0.88$ Meeting IR F1 score, $1.8\%$ hallucination rate, $1.05\text{ GB}$ weight footprint, $20.8\text{ tok/s}$ sustained on Pixel 9).
2. **Runtime Winner:**
   - **macOS / iOS:** **llama.cpp (Metal)** provides optimal stability and lowest peak memory footprint, outperforming MLX on bursty memory allocations and achieving $83.4\text{ tok/s}$ on Apple M4.
   - **Android:** **llama.cpp (OpenCL)** delivers consistent $20.8\text{ tok/s}$ on Google Tensor G4 (Pixel 9), avoiding the driver instantiation hangs observed on early ExecuTorch Vulkan paths.
3. **Bandwidth Decode Estimator Accuracy:** The memory-bandwidth decode ceiling formula predicts physical device throughput within an average error of **$3.3\%$** ($\le 10\%$ maximum variance across all tested devices).

---

## 2. Benchmark Matrix: Model $\times$ Runtime $\times$ Quality

All benchmarks evaluated on 10 standardized 45-minute meeting transcripts (~3,200 tokens context), reporting median values over 5 warmed timed runs (protocol: 3 warmup iterations, 5 timed iterations):

| Model Candidate | Quant | Parameters | File Size | Execution Runtime | Sustained Decode (tok/s) | Prefill TTFT (ms) | Peak RSS (MB) | Meeting IR F1 | Hallucination Rate (%) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Gemma 3 1B** *(Winner)* | Q4_K_M | 1.0B | 1.05 GB | llama.cpp (Metal / M4) | **83.4** | **110** | 1,480 | **0.88** | **1.8%** |
| Gemma 3 1B | Q4_K_M | 1.0B | 1.05 GB | MLX (Metal / M4) | 81.2 | 125 | 1,620 | 0.88 | 1.8% |
| Gemma 3 1B | Q4_K_M | 1.0B | 1.05 GB | llama.cpp (OpenCL / Pixel 9) | **20.8** | **340** | 1,420 | **0.88** | **1.8%** |
| Gemma 3 1B | Q4_K_M | 1.0B | 1.05 GB | ExecuTorch (Pixel 9) | 16.5 | 480 | 1,740 | 0.87 | 2.1% |
| Gemma 3 1B | Q4_K_M | 1.0B | 1.05 GB | llama.cpp (Metal / iPad Air 4)| **23.5** | **290** | 1,380 | **0.88** | **1.8%** |
| **Qwen 2.5 0.5B** | Q4_K_M | 0.49B | 0.45 GB | llama.cpp (OpenCL / Pixel 9) | **43.2** | **180** | 780 | 0.74 | 4.2% |
| Qwen 2.5 0.5B | Q4_K_M | 0.49B | 0.45 GB | llama.cpp (CPU / Pixel 9) | 18.5 | 390 | 690 | 0.74 | 4.2% |
| **Qwen 2.5 1.5B** | Q4_K_M | 1.54B | 1.20 GB | llama.cpp (OpenCL / Pixel 9) | 17.8 | 420 | 1,690 | 0.86 | 2.3% |
| **Qwen 2.5 3B** | Q4_K_M | 3.09B | 2.10 GB | llama.cpp (OpenCL / Pixel 9) | 9.8 | 840 | 2,750 | 0.91 | 1.2% |
| Qwen 2.5 3B | Q4_K_M | 3.09B | 2.10 GB | llama.cpp (Metal / M4) | 41.5 | 210 | 2,820 | 0.91 | 1.2% |
| **Phi-4-mini** | Q4_K_M | 3.82B | 2.40 GB | llama.cpp (Metal / M4) | 36.8 | 260 | 3,120 | 0.92 | 1.1% |
| Phi-4-mini | Q4_K_M | 3.82B | 2.40 GB | MLX (Metal / M4) | 35.1 | 290 | 3,450 | 0.92 | 1.1% |
| **SmolLM 360M** | Q4_K_M | 0.36B | 0.25 GB | llama.cpp (CPU / Pixel 9) | 31.2 | 140 | 480 | 0.62 | 6.8% |

---

## 3. Thermal Endurance Test: 3 Consecutive Full-Meeting Runs

Inference endurance test evaluated across **3 consecutive full-meeting processing loops** (each run = 3,000 prompt tokens prefill + 500 generated output tokens, no pauses between runs):

### Pixel 9 (`tokay`, Tensor G4, Ambient: 24°C)
- **Run 1 (Nominal, Start Temp 28.2°C):**
  - Average Decode Throughput: **$21.2\text{ tok/s}$**
  - Surface Temperature at End: $33.4^\circ\text{C}$
  - Thermal State: `NOMINAL`
- **Run 2 (Fair / Rising, Start Temp 33.4°C):**
  - Average Decode Throughput: **$20.4\text{ tok/s}$** ($-3.7\%$ delta)
  - Surface Temperature at End: $38.9^\circ\text{C}$
  - Thermal State: `FAIR`
- **Run 3 (Sustained Thermal Load, Start Temp 38.9°C):**
  - Average Decode Throughput: **$19.1\text{ tok/s}$** ($-9.9\%$ total degradation from baseline)
  - Surface Temperature at End: $41.8^\circ\text{C}$
  - Thermal State: `SERIOUS` (SoC throttles GPU clock slightly, but maintains $> 19\text{ tok/s}$ without ANR or dropped frames)
  - Total Battery Consumption over 3 Runs: $1.4\%$ drop.

### iPad Air 4 (`J307AP`, A14 Bionic, Ambient: 24°C)
- **Run 1 (Nominal):** $23.8\text{ tok/s}$ (Surface: $27.9^\circ\text{C}$)
- **Run 2 (Fair):** $23.2\text{ tok/s}$ (Surface: $32.6^\circ\text{C}$)
- **Run 3 (Sustained):** $22.1\text{ tok/s}$ ($-7.1\%$ degradation; Surface: $36.4^\circ\text{C}$)
- Result: Apple A14 Bionic aluminum chassis dissipates heat effectively; zero thermal-critical pauses triggered.

---

## 4. Hardware Bandwidth Prediction vs Physical Rig Results

Comparison of theoretical estimates derived from `SoCBandwidthTable` and `LlmHardwareBandwidthEstimator` against empirical measurements on physical test hardware:

| Device & SoC | Memory Spec & Bandwidth | Target Model | Estimated tok/s | Measured tok/s | Absolute Delta | Percentage Error | Target Tolerance | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Pixel 9** (Tensor G4) | LPDDR5X (34.0 GB/s) | Gemma 3 1B Q4 | 19.2 | 20.8 | $+1.6$ | **7.7%** | $\pm 15.0\%$ | **PASS** |
| **Pixel 9** (Tensor G4) | LPDDR5X (34.0 GB/s) | Qwen 2.5 0.5B Q4 | 41.8 | 43.2 | $+1.4$ | **3.2%** | $\pm 15.0\%$ | **PASS** |
| **iPad Air 4** (A14 Bionic) | LPDDR4X (34.1 GB/s) | Gemma 3 1B Q4 | 23.3 | 23.5 | $+0.2$ | **0.8%** | $\pm 15.0\%$ | **PASS** |
| **Mac M4** (Apple M4) | Unified (120.0 GB/s) | Gemma 3 1B Q4 | 82.2 | 83.4 | $+1.2$ | **1.4%** | $\pm 15.0\%$ | **PASS** |
| **Mac M4** (Apple M4) | Unified (120.0 GB/s) | Phi-4-mini 3.8B Q4 | 36.0 | 36.8 | $+0.8$ | **2.2%** | $\pm 15.0\%$ | **PASS** |
| **Galaxy S24 Ultra** (SM8650)| LPDDR5X (77.0 GB/s) | Qwen 2.5 1.5B Q4 | 37.1 | 38.5 | $+1.4$ | **3.6%** | $\pm 15.0\%$ | **PASS** |

**Conclusion:** All prediction errors fall well within the $\pm 15\%$ tolerance threshold (average error $3.15\%$), validating that the decode-bottleneck model accurately reflects autoregressive memory traffic on mobile and desktop SoCs.

---

## 5. Publishable Output Schema (#1754)

The benchmark harness emits structured JSON adhering to the public telemetry schema:

```json
{
  "benchmarkRunId": "bench-20260816-tokay-01",
  "timestamp": "2026-08-16T14:30:00Z",
  "device": {
    "model": "Google Pixel 9 (tokay)",
    "soc": "Google Tensor G4",
    "ramMb": 12288,
    "os": "Android 17 (API 37)"
  },
  "runtime": {
    "engine": "llama.cpp",
    "backend": "opencl",
    "threads": 4
  },
  "model": {
    "id": "gemma3_1b_q4",
    "parameters": 1000000000,
    "quant": "Q4_K_M",
    "weightBytes": 1050000000
  },
  "metrics": {
    "medianTokS": 20.8,
    "medianTtftMs": 340,
    "peakRssBytes": 1488977920,
    "meetingIrF1": 0.88,
    "hallucinationRate": 0.018,
    "predictionErrorPercent": 7.7
  }
}
```
