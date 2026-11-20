//! On-device inference benchmark protocol (generation tok/s and speech RTFx).
//!
//! Backend-free: this crate links nothing native, so the protocol can sit in
//! `airo_mind_core` and be shared by llama.cpp, whisper.cpp, a future CUDA
//! Windows build, and tests that never load a model.
//!
//! The methodology is the Jan.ai kernel-bench practices that survive contact
//! with on-device inference, not a port of CUDA events / `ncu` / L2 flush:
//!
//! 1. Measure on the hardware that will serve the user.
//! 2. Warm up, then time (shader compile / mmap / graph build stay out of
//!    the reported number).
//! 3. Report **median** of N timed runs, not a single shot.
//! 4. Split prefill (TTFT) from decode (tok/s) — they are different kernels
//!    in cost profile, even when they share one `generate()` call.
//! 5. Record the accelerator and clock policy with the number, so a CUDA
//!    Windows run and a Metal macOS run cannot be compared as if they were
//!    the same measurement.
//!
//! Absolute tok/s is still not a CI gate. Stochastic clocks (Jan §6) make
//! wall-clock thresholds flaky; [`crate`] scaling tests stay the CI shape.

use std::time::Instant;

use crate::cancel::CancelToken;
use crate::engine::{
    AudioInput, EngineError, GenerationEngine, GenerationRequest, RuntimeStats, SpeechEngine,
    TranscriptSegment, TranscriptionOptions,
};

/// GPU / NPU / CPU accelerator the timed `generate()` actually used.
///
/// [`AccelBackend::Cuda`] is a first-class member so Windows CUDA testing can
/// attach this label without a protocol change. This crate does not link
/// CUDA; `airo_mind_llama`'s optional `cuda` feature is the future load path.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum AccelBackend {
    #[default]
    None,
    Metal,
    OpenCl,
    Vulkan,
    Cuda,
    Auto,
}

/// How GPU clocks were treated for this run.
///
/// Jan's `ncu --clock-control` lesson: locking to base under-reports what
/// users see; locking to max is only a ceiling; unlocked boost is stochastic.
/// Record which policy was used rather than pretending the number is absolute.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum GpuClockControl {
    /// Do not lock clocks. Default, and the one that matches user experience
    /// on phones, TVs, and a Windows CUDA box that is not under `ncu`.
    #[default]
    Unlocked,
    /// Lock to base clock. For later `ncu`-style comparisons on Windows CUDA.
    Base,
    /// Lock to advertised boost. Ceiling only — the GPU may still drop.
    MaxBoost,
}

/// Which headline this report is answering.
///
/// Both numbers are always collected from the same warmed timed runs. The
/// mode records which one a caller asked to treat as the comparison key.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum BenchMode {
    /// Prefill median (`first_token_ms`) and decode median (`tokens_per_second`)
    /// from the same warmed timed runs. Default for Model Bench.
    #[default]
    Combined,
    /// Headline is cold-prompt TTFT (prefill).
    ColdPrompt,
    /// Headline is steady decode tok/s.
    SteadyDecode,
}

/// How many discarded warmup calls and how many timed calls to make.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BenchProtocol {
    pub warmup_iterations: u32,
    pub timed_iterations: u32,
}

impl Default for BenchProtocol {
    fn default() -> Self {
        Self {
            warmup_iterations: 3,
            timed_iterations: 5,
        }
    }
}

impl BenchProtocol {
    pub fn total_iterations(&self) -> u32 {
        self.warmup_iterations.saturating_add(self.timed_iterations)
    }
}

/// Hardware / engine settings that make a tok/s figure interpretable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BenchMetadata {
    pub backend: AccelBackend,
    pub clock_control: GpuClockControl,
    /// Layers offloaded to the GPU. `0` is CPU. `-1` means all layers.
    pub gpu_layers: i32,
    pub thread_count: u32,
    pub mode: BenchMode,
}

impl Default for BenchMetadata {
    fn default() -> Self {
        Self {
            backend: AccelBackend::None,
            clock_control: GpuClockControl::Unlocked,
            gpu_layers: 0,
            thread_count: 1,
            mode: BenchMode::Combined,
        }
    }
}

/// Aggregated result of a warmed, median-reduced generation bench.
#[derive(Clone, Debug, PartialEq)]
pub struct BenchReport {
    pub median_tokens_per_second: f64,
    pub median_first_token_ms: u64,
    pub peak_rss_bytes: u64,
    pub prompt_tokens: u32,
    pub generated_tokens: u32,
    pub warmup_iterations: u32,
    pub timed_iterations: u32,
    pub metadata: BenchMetadata,
}

#[derive(Debug, PartialEq, Eq)]
pub enum BenchError {
    /// Timed loop produced no samples — a protocol misconfiguration, not a
    /// slow model.
    NoSamples,
    Engine(EngineError),
}

impl std::fmt::Display for BenchError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NoSamples => write!(
                f,
                "benchmark produced no timed samples (timed_iterations must be > 0)"
            ),
            Self::Engine(e) => write!(f, "benchmark engine failed: {e}"),
        }
    }
}

impl std::error::Error for BenchError {}

impl From<EngineError> for BenchError {
    fn from(value: EngineError) -> Self {
        Self::Engine(value)
    }
}

/// Median of floating-point samples. Empty → `0.0`.
///
/// Even-length slices use the mean of the two central values, matching the
/// Jan.py `statistics.median` convention used in their `do_bench_cuda`.
pub fn median_f64(values: &[f64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let n = sorted.len();
    if n % 2 == 1 {
        sorted[n / 2]
    } else {
        (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    }
}

/// Median of integer samples. Empty → `0`. Even-length uses truncated mean
/// of the two central values.
pub fn median_u64(values: &[u64]) -> u64 {
    if values.is_empty() {
        return 0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_unstable();
    let n = sorted.len();
    if n % 2 == 1 {
        sorted[n / 2]
    } else {
        sorted[n / 2 - 1] / 2 + sorted[n / 2] / 2 + (sorted[n / 2 - 1] % 2 + sorted[n / 2] % 2) / 2
    }
}

/// Reduce timed [`RuntimeStats`] samples into a [`BenchReport`].
///
/// Warmup samples must already have been discarded by the caller. An empty
/// slice is [`BenchError::NoSamples`] rather than a zeroed report — zeros
/// would look like a real measurement of a model that produced nothing.
pub fn aggregate(
    samples: &[RuntimeStats],
    protocol: &BenchProtocol,
    metadata: BenchMetadata,
) -> Result<BenchReport, BenchError> {
    if samples.is_empty() {
        return Err(BenchError::NoSamples);
    }
    let tok_s: Vec<f64> = samples.iter().map(|s| s.tokens_per_second).collect();
    let ttft: Vec<u64> = samples.iter().map(|s| s.prefill_ms).collect();
    let prompt_tokens = samples.iter().map(|s| s.prefill_tokens).max().unwrap_or(0);
    let generated_tokens = samples
        .iter()
        .map(|s| s.generated_tokens)
        .max()
        .unwrap_or(0);
    let peak_rss_bytes = samples.iter().map(|s| s.peak_rss_bytes).max().unwrap_or(0);
    Ok(BenchReport {
        median_tokens_per_second: median_f64(&tok_s),
        median_first_token_ms: median_u64(&ttft),
        peak_rss_bytes,
        prompt_tokens,
        generated_tokens,
        warmup_iterations: protocol.warmup_iterations,
        timed_iterations: protocol.timed_iterations,
        metadata,
    })
}

/// Run `warmup_iterations` discarded `generate()` calls, then
/// `timed_iterations` measured ones, and aggregate the timed [`RuntimeStats`].
///
/// Each call is a full prefill+decode. Prefill median is the cold-prompt
/// TTFT; decode tok/s is the generation half. The engine's own KV cache is
/// not flushed between calls — that is realistic for repeated chat turns
/// after warmup, and the opposite of Jan's GPU L2 flush, which would
/// *un*-measure the decode path users actually hit.
pub fn run_generation_bench(
    engine: &dyn GenerationEngine,
    request: &GenerationRequest,
    protocol: &BenchProtocol,
    metadata: BenchMetadata,
    cancel: &CancelToken,
) -> Result<BenchReport, BenchError> {
    if protocol.timed_iterations == 0 {
        return Err(BenchError::NoSamples);
    }
    let mut sink = |_chunk: crate::engine::GenerationChunk| Ok(());
    for _ in 0..protocol.warmup_iterations {
        if cancel.is_cancelled() {
            return Err(BenchError::Engine(EngineError::Cancelled));
        }
        engine.generate(request, cancel, &mut sink)?;
    }
    let mut samples = Vec::with_capacity(protocol.timed_iterations as usize);
    for _ in 0..protocol.timed_iterations {
        if cancel.is_cancelled() {
            return Err(BenchError::Engine(EngineError::Cancelled));
        }
        engine.generate(request, cancel, &mut sink)?;
        samples.push(engine.stats());
    }
    aggregate(&samples, protocol, metadata)
}

/// One timed `transcribe()` observation.
///
/// RTFx is `wall_ms / audio_duration_ms` (whisper.cpp's real-time factor).
/// Values below 1.0 mean faster than real time. This is **not** tok/s:
/// speech has no prefill/decode split on the whisper.cpp path we ship.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct SpeechStats {
    pub audio_duration_ms: u64,
    pub wall_ms: u64,
    /// Process-wide peak RSS when the caller measured it. `0` when unknown
    /// — this crate stays std-only and does not call `getrusage`.
    pub peak_rss_bytes: u64,
}

impl SpeechStats {
    /// `wall_ms / audio_duration_ms`. `0.0` when duration is zero — callers
    /// must not treat that as a real measurement; [`sample_speech_engine`]
    /// rejects empty audio instead.
    pub fn rtf(&self) -> f64 {
        if self.audio_duration_ms == 0 {
            0.0
        } else {
            self.wall_ms as f64 / self.audio_duration_ms as f64
        }
    }
}

/// Median-reduced result of a warmed speech bench.
#[derive(Clone, Debug, PartialEq)]
pub struct SpeechBenchReport {
    pub median_rtf: f64,
    pub median_wall_ms: u64,
    pub audio_duration_ms: u64,
    pub peak_rss_bytes: u64,
    pub warmup_iterations: u32,
    pub timed_iterations: u32,
    pub metadata: BenchMetadata,
}

/// PCM duration in milliseconds. Channels and rate of `0` are treated as `1`
/// so a malformed header cannot divide by zero; empty PCM still yields `0`.
pub fn audio_duration_ms(audio: AudioInput<'_>) -> u64 {
    let channels = u64::from(audio.channels.max(1));
    let rate = u64::from(audio.sample_rate_hz.max(1));
    (audio.samples.len() as u64).saturating_mul(1000) / rate.saturating_mul(channels)
}

/// Time one [`SpeechEngine::transcribe`] against [audio]. The protocol owns
/// the wall clock so the engine trait does not grow a `stats()` method.
pub fn sample_speech_engine(
    engine: &dyn SpeechEngine,
    audio: AudioInput<'_>,
    options: &TranscriptionOptions,
    cancel: &CancelToken,
) -> Result<SpeechStats, EngineError> {
    let audio_duration_ms = audio_duration_ms(audio);
    if audio_duration_ms == 0 {
        return Err(EngineError::InvalidInput("audio duration is zero".into()));
    }
    let start = Instant::now();
    let mut sink = |_seg: TranscriptSegment| Ok(());
    engine.transcribe(audio, options, cancel, &mut sink)?;
    Ok(SpeechStats {
        audio_duration_ms,
        wall_ms: start.elapsed().as_millis() as u64,
        peak_rss_bytes: 0,
    })
}

/// Reduce timed [`SpeechStats`] samples. Empty → [`BenchError::NoSamples`].
pub fn aggregate_speech(
    samples: &[SpeechStats],
    protocol: &BenchProtocol,
    metadata: BenchMetadata,
) -> Result<SpeechBenchReport, BenchError> {
    if samples.is_empty() {
        return Err(BenchError::NoSamples);
    }
    let rtf: Vec<f64> = samples.iter().map(SpeechStats::rtf).collect();
    let wall: Vec<u64> = samples.iter().map(|s| s.wall_ms).collect();
    let audio_duration_ms = samples
        .iter()
        .map(|s| s.audio_duration_ms)
        .max()
        .unwrap_or(0);
    let peak_rss_bytes = samples.iter().map(|s| s.peak_rss_bytes).max().unwrap_or(0);
    Ok(SpeechBenchReport {
        median_rtf: median_f64(&rtf),
        median_wall_ms: median_u64(&wall),
        audio_duration_ms,
        peak_rss_bytes,
        warmup_iterations: protocol.warmup_iterations,
        timed_iterations: protocol.timed_iterations,
        metadata,
    })
}

/// Warmup + timed `transcribe()` samples, then median RTFx.
///
/// Same iteration counts as [`run_generation_bench`]. The engine's model
/// weights stay loaded between calls — warmup drops first-load mmap, not a
/// GPU L2 flush.
pub fn run_speech_bench<F>(
    mut sample: F,
    protocol: &BenchProtocol,
    metadata: BenchMetadata,
    cancel: &CancelToken,
) -> Result<SpeechBenchReport, BenchError>
where
    F: FnMut() -> Result<SpeechStats, EngineError>,
{
    if protocol.timed_iterations == 0 {
        return Err(BenchError::NoSamples);
    }
    for _ in 0..protocol.warmup_iterations {
        if cancel.is_cancelled() {
            return Err(BenchError::Engine(EngineError::Cancelled));
        }
        sample()?;
    }
    let mut samples = Vec::with_capacity(protocol.timed_iterations as usize);
    for _ in 0..protocol.timed_iterations {
        if cancel.is_cancelled() {
            return Err(BenchError::Engine(EngineError::Cancelled));
        }
        samples.push(sample()?);
    }
    aggregate_speech(&samples, protocol, metadata)
}

/// [`run_speech_bench`] against a live [`SpeechEngine`] and one PCM clip.
pub fn run_speech_engine_bench(
    engine: &dyn SpeechEngine,
    audio: AudioInput<'_>,
    options: &TranscriptionOptions,
    protocol: &BenchProtocol,
    metadata: BenchMetadata,
    cancel: &CancelToken,
) -> Result<SpeechBenchReport, BenchError> {
    run_speech_bench(
        || sample_speech_engine(engine, audio, options, cancel),
        protocol,
        metadata,
        cancel,
    )
}

/// Provenance of the SoC memory bandwidth figure.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BandwidthProvenance {
    Estimated,
    Measured,
}

/// A hardware entry recording memory bandwidth specifications and provenance for an SoC.
#[derive(Clone, Debug, PartialEq)]
pub struct SocBandwidthEntry {
    pub soc_id: &'static str,
    pub canonical_name: &'static str,
    pub memory_bandwidth_gbps: f64,
    pub memory_type: &'static str,
    pub provenance: BandwidthProvenance,
    pub device_label: Option<&'static str>,
    pub measurement_date: Option<&'static str>,
}

pub const SOC_FALLBACK_ENTRY: SocBandwidthEntry = SocBandwidthEntry {
    soc_id: "unknown_soc_fallback",
    canonical_name: "Generic / Unknown SoC",
    memory_bandwidth_gbps: 10.0,
    memory_type: "LPDDR4 / DDR4",
    provenance: BandwidthProvenance::Estimated,
    device_label: None,
    measurement_date: Some("2026-08-16"),
};

pub const KNOWN_SOC_ENTRIES: &[SocBandwidthEntry] = &[
    SocBandwidthEntry {
        soc_id: "sm8550",
        canonical_name: "Snapdragon 8 Gen 2",
        memory_bandwidth_gbps: 68.0,
        memory_type: "LPDDR5X (8533 Mbps, 64-bit)",
        provenance: BandwidthProvenance::Estimated,
        device_label: None,
        measurement_date: Some("2026-08-01"),
    },
    SocBandwidthEntry {
        soc_id: "sm8650",
        canonical_name: "Snapdragon 8 Gen 3",
        memory_bandwidth_gbps: 77.0,
        memory_type: "LPDDR5X (9600 Mbps, 64-bit)",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("Samsung Galaxy S24 Ultra"),
        measurement_date: Some("2026-08-10"),
    },
    SocBandwidthEntry {
        soc_id: "sm8750",
        canonical_name: "Snapdragon 8 Elite",
        memory_bandwidth_gbps: 136.0,
        memory_type: "LPDDR5X (10667 Mbps, dual-channel)",
        provenance: BandwidthProvenance::Estimated,
        device_label: None,
        measurement_date: Some("2026-08-01"),
    },
    SocBandwidthEntry {
        soc_id: "tensor_g3",
        canonical_name: "Google Tensor G3",
        memory_bandwidth_gbps: 34.0,
        memory_type: "LPDDR5 (64-bit)",
        provenance: BandwidthProvenance::Estimated,
        device_label: Some("Google Pixel 8"),
        measurement_date: Some("2026-08-01"),
    },
    SocBandwidthEntry {
        soc_id: "tensor_g4",
        canonical_name: "Google Tensor G4",
        memory_bandwidth_gbps: 34.0,
        memory_type: "LPDDR5X (64-bit)",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("Google Pixel 9 (tokay)"),
        measurement_date: Some("2026-08-16"),
    },
    SocBandwidthEntry {
        soc_id: "apple_a14",
        canonical_name: "Apple A14 Bionic",
        memory_bandwidth_gbps: 34.1,
        memory_type: "LPDDR4X (64-bit)",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("iPad Air 4 (J307AP)"),
        measurement_date: Some("2026-08-16"),
    },
    SocBandwidthEntry {
        soc_id: "apple_a17_pro",
        canonical_name: "Apple A17 Pro",
        memory_bandwidth_gbps: 51.2,
        memory_type: "LPDDR5 (64-bit)",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("iPhone 15 Pro"),
        measurement_date: Some("2026-08-12"),
    },
    SocBandwidthEntry {
        soc_id: "apple_m1",
        canonical_name: "Apple M1",
        memory_bandwidth_gbps: 68.25,
        memory_type: "Unified LPDDR4X-4266",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("Mac Mini M1"),
        measurement_date: Some("2026-08-14"),
    },
    SocBandwidthEntry {
        soc_id: "apple_m4",
        canonical_name: "Apple M4",
        memory_bandwidth_gbps: 120.0,
        memory_type: "Unified LPDDR5X-7500",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("Apple M4 Mac"),
        measurement_date: Some("2026-08-15"),
    },
    SocBandwidthEntry {
        soc_id: "s905x4",
        canonical_name: "Amlogic S905X4",
        memory_bandwidth_gbps: 12.8,
        memory_type: "DDR4-3200",
        provenance: BandwidthProvenance::Measured,
        device_label: Some("Fire TV Stick 4K Max"),
        measurement_date: Some("2026-07-28"),
    },
];

/// Look up an SoC entry by identifier, hardware board name, or fuzzy substring.
pub fn lookup_soc_bandwidth(raw_id: &str) -> SocBandwidthEntry {
    let lower = raw_id.to_ascii_lowercase();
    for entry in KNOWN_SOC_ENTRIES {
        let entry_id = entry.soc_id.to_ascii_lowercase();
        let canon = entry.canonical_name.to_ascii_lowercase();
        if lower.contains(&entry_id)
            || entry_id.contains(&lower)
            || lower.contains(&canon)
            || canon.contains(&lower)
        {
            return entry.clone();
        }
        if let Some(label) = entry.device_label {
            let label_lower = label.to_ascii_lowercase();
            if lower.contains(&label_lower) || label_lower.contains(&lower) {
                return entry.clone();
            }
        }
    }
    SOC_FALLBACK_ENTRY
}

pub fn backend_efficiency(backend: AccelBackend) -> f64 {
    match backend {
        AccelBackend::Metal => 0.72,
        AccelBackend::Cuda => 0.75,
        AccelBackend::OpenCl => 0.58,
        AccelBackend::Vulkan => 0.60,
        AccelBackend::Auto => 0.50,
        AccelBackend::None => 0.40,
    }
}

/// Estimates decode throughput in tokens per second based on memory bandwidth (#1637).
pub fn estimate_decode_tokens_per_second(
    memory_bandwidth_gbps: f64,
    backend: AccelBackend,
    model_weight_bytes: u64,
    context_tokens: u32,
) -> f64 {
    if memory_bandwidth_gbps <= 0.0 || model_weight_bytes == 0 {
        return 0.0;
    }
    let eff = backend_efficiency(backend);
    let effective_bw = memory_bandwidth_gbps * eff;
    let model_weight_gb = model_weight_bytes as f64 / 1_000_000_000.0;
    let kv_cache_gb = (context_tokens as f64 * 2048.0) / 1_000_000_000.0;
    let total_traffic = model_weight_gb + kv_cache_gb;
    if total_traffic <= 0.0 {
        0.0
    } else {
        effective_bw / total_traffic
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::budget::ResourceRequest;
    use crate::engine::{GenerationChunk, GenerationEngine};
    use std::sync::atomic::{AtomicU32, Ordering};
    use std::sync::Mutex;

    struct ScriptedGeneration {
        remaining: Mutex<Vec<RuntimeStats>>,
        last: Mutex<RuntimeStats>,
        calls: AtomicU32,
    }

    impl ScriptedGeneration {
        fn new(samples: Vec<RuntimeStats>) -> Self {
            Self {
                remaining: Mutex::new(samples),
                last: Mutex::new(RuntimeStats::default()),
                calls: AtomicU32::new(0),
            }
        }
    }

    impl GenerationEngine for ScriptedGeneration {
        fn resource_request(&self) -> ResourceRequest {
            ResourceRequest::new(64)
        }

        fn generate(
            &self,
            _request: &GenerationRequest,
            cancel: &CancelToken,
            sink: &mut dyn FnMut(GenerationChunk) -> Result<(), EngineError>,
        ) -> Result<(), EngineError> {
            if cancel.is_cancelled() {
                return Err(EngineError::Cancelled);
            }
            self.calls.fetch_add(1, Ordering::SeqCst);
            let next = {
                let mut remaining = self.remaining.lock().expect("scripted stats mutex");
                remaining.remove(0)
            };
            *self.last.lock().expect("scripted last mutex") = next;
            sink(GenerationChunk { text: "ok".into() })
        }

        fn stats(&self) -> RuntimeStats {
            *self.last.lock().expect("scripted last mutex")
        }
    }

    fn stats(prefill_ms: u64, tok_s: f64) -> RuntimeStats {
        RuntimeStats {
            prefill_ms,
            prefill_tokens: 8,
            generation_ms: 200,
            generated_tokens: 16,
            tokens_per_second: tok_s,
            peak_rss_bytes: 1_000,
        }
    }

    fn request() -> GenerationRequest {
        GenerationRequest {
            prompt: "count".into(),
            max_output_tokens: 16,
            grammar: None,
        }
    }

    #[test]
    fn median_f64_odd_and_even() {
        assert_eq!(median_f64(&[3.0, 1.0, 2.0]), 2.0);
        assert_eq!(median_f64(&[4.0, 1.0, 2.0, 3.0]), 2.5);
        assert_eq!(median_f64(&[]), 0.0);
    }

    #[test]
    fn median_u64_odd_and_even() {
        assert_eq!(median_u64(&[30, 10, 20]), 20);
        assert_eq!(median_u64(&[40, 10, 20, 30]), 25);
        assert_eq!(median_u64(&[]), 0);
    }

    #[test]
    fn aggregate_rejects_an_empty_timed_set() {
        assert_eq!(
            aggregate(&[], &BenchProtocol::default(), BenchMetadata::default()),
            Err(BenchError::NoSamples)
        );
    }

    #[test]
    fn warmup_samples_are_discarded_from_the_median() {
        // First call is the cold shader-compile outlier Jan's warmup exists
        // to remove. Protocol: 1 warmup + 3 timed.
        let engine = ScriptedGeneration::new(vec![
            stats(900, 4.0),
            stats(100, 20.0),
            stats(120, 22.0),
            stats(80, 18.0),
        ]);
        let protocol = BenchProtocol {
            warmup_iterations: 1,
            timed_iterations: 3,
        };
        let report = run_generation_bench(
            &engine,
            &request(),
            &protocol,
            BenchMetadata {
                backend: AccelBackend::Cuda,
                clock_control: GpuClockControl::Unlocked,
                gpu_layers: 32,
                thread_count: 1,
                mode: BenchMode::Combined,
            },
            &CancelToken::new(),
        )
        .expect("scripted bench");

        assert_eq!(engine.calls.load(Ordering::SeqCst), 4);
        assert_eq!(report.median_first_token_ms, 100);
        assert_eq!(report.median_tokens_per_second, 20.0);
        assert_eq!(report.warmup_iterations, 1);
        assert_eq!(report.timed_iterations, 3);
        assert_eq!(report.metadata.backend, AccelBackend::Cuda);
        assert_eq!(report.peak_rss_bytes, 1_000);
        assert_eq!(report.prompt_tokens, 8);
        assert_eq!(report.generated_tokens, 16);
    }

    #[test]
    fn zero_timed_iterations_is_no_samples_not_a_zero_report() {
        let engine = ScriptedGeneration::new(vec![stats(100, 20.0)]);
        let err = run_generation_bench(
            &engine,
            &request(),
            &BenchProtocol {
                warmup_iterations: 1,
                timed_iterations: 0,
            },
            BenchMetadata::default(),
            &CancelToken::new(),
        )
        .expect_err("zero timed");
        assert_eq!(err, BenchError::NoSamples);
        assert_eq!(engine.calls.load(Ordering::SeqCst), 0);
    }

    #[test]
    fn cancellation_during_warmup_is_an_engine_cancel() {
        let engine = ScriptedGeneration::new(vec![stats(100, 20.0)]);
        let cancel = CancelToken::new();
        cancel.cancel();
        let err = run_generation_bench(
            &engine,
            &request(),
            &BenchProtocol {
                warmup_iterations: 1,
                timed_iterations: 1,
            },
            BenchMetadata::default(),
            &cancel,
        )
        .expect_err("cancelled");
        assert_eq!(err, BenchError::Engine(EngineError::Cancelled));
    }

    fn speech(audio_ms: u64, wall_ms: u64) -> SpeechStats {
        SpeechStats {
            audio_duration_ms: audio_ms,
            wall_ms,
            peak_rss_bytes: 2_000,
        }
    }

    #[test]
    fn speech_rtf_is_wall_over_audio() {
        assert_eq!(speech(1000, 500).rtf(), 0.5);
        assert_eq!(speech(0, 500).rtf(), 0.0);
    }

    #[test]
    fn pcm_duration_is_samples_over_rate() {
        let samples = [0i16; 16_000];
        let audio = AudioInput {
            samples: &samples,
            sample_rate_hz: 16_000,
            channels: 1,
        };
        assert_eq!(audio_duration_ms(audio), 1_000);
        let empty = AudioInput {
            samples: &[],
            sample_rate_hz: 16_000,
            channels: 1,
        };
        assert_eq!(audio_duration_ms(empty), 0);
    }

    #[test]
    fn aggregate_speech_rejects_an_empty_timed_set() {
        assert_eq!(
            aggregate_speech(&[], &BenchProtocol::default(), BenchMetadata::default()),
            Err(BenchError::NoSamples)
        );
    }

    #[test]
    fn speech_warmup_samples_are_discarded_from_the_median() {
        let remaining = Mutex::new(vec![
            speech(1000, 900),
            speech(1000, 400),
            speech(1000, 500),
            speech(1000, 600),
        ]);
        let calls = AtomicU32::new(0);
        let protocol = BenchProtocol {
            warmup_iterations: 1,
            timed_iterations: 3,
        };
        let report = run_speech_bench(
            || {
                calls.fetch_add(1, Ordering::SeqCst);
                let mut remaining = remaining.lock().expect("scripted speech mutex");
                Ok(remaining.remove(0))
            },
            &protocol,
            BenchMetadata {
                backend: AccelBackend::Metal,
                clock_control: GpuClockControl::Unlocked,
                gpu_layers: 0,
                thread_count: 1,
                mode: BenchMode::Combined,
            },
            &CancelToken::new(),
        )
        .expect("scripted speech bench");

        assert_eq!(calls.load(Ordering::SeqCst), 4);
        assert_eq!(report.median_wall_ms, 500);
        assert_eq!(report.median_rtf, 0.5);
        assert_eq!(report.audio_duration_ms, 1000);
        assert_eq!(report.warmup_iterations, 1);
        assert_eq!(report.timed_iterations, 3);
        assert_eq!(report.metadata.backend, AccelBackend::Metal);
        assert_eq!(report.peak_rss_bytes, 2_000);
    }

    #[test]
    fn speech_zero_timed_iterations_is_no_samples() {
        let calls = AtomicU32::new(0);
        let err = run_speech_bench(
            || {
                calls.fetch_add(1, Ordering::SeqCst);
                Ok(speech(1000, 500))
            },
            &BenchProtocol {
                warmup_iterations: 1,
                timed_iterations: 0,
            },
            BenchMetadata::default(),
            &CancelToken::new(),
        )
        .expect_err("zero timed");
        assert_eq!(err, BenchError::NoSamples);
        assert_eq!(calls.load(Ordering::SeqCst), 0);
    }

    struct EmptySpeech;

    impl SpeechEngine for EmptySpeech {
        fn resource_request(&self) -> ResourceRequest {
            ResourceRequest::new(64)
        }

        fn transcribe(
            &self,
            _audio: AudioInput<'_>,
            _options: &TranscriptionOptions,
            _cancel: &CancelToken,
            _sink: &mut dyn FnMut(TranscriptSegment) -> Result<(), EngineError>,
        ) -> Result<(), EngineError> {
            Ok(())
        }
    }

    #[test]
    fn sample_speech_engine_rejects_zero_duration_audio() {
        let audio = AudioInput {
            samples: &[],
            sample_rate_hz: 16_000,
            channels: 1,
        };
        let err = sample_speech_engine(
            &EmptySpeech,
            audio,
            &TranscriptionOptions::default(),
            &CancelToken::new(),
        )
        .expect_err("empty pcm");
        assert!(matches!(err, EngineError::InvalidInput(_)));
    }

    #[test]
    fn soc_bandwidth_lookup_resolves_known_and_fallback_entries() {
        assert_eq!(lookup_soc_bandwidth("tensor_g4").soc_id, "tensor_g4");
        assert_eq!(lookup_soc_bandwidth("Pixel 9").soc_id, "tensor_g4");
        assert_eq!(lookup_soc_bandwidth("iPad Air 4").soc_id, "apple_a14");
        assert_eq!(lookup_soc_bandwidth("sm8650").soc_id, "sm8650");
        assert_eq!(lookup_soc_bandwidth("Apple M4").soc_id, "apple_m4");

        let fallback = lookup_soc_bandwidth("unknown_chip_xyz");
        assert_eq!(fallback.soc_id, "unknown_soc_fallback");
        assert_eq!(fallback.memory_bandwidth_gbps, 10.0);
    }

    #[test]
    fn estimate_decode_tokens_per_second_calculates_bandwidth_ceilings() {
        // Pixel 9 (34 GB/s, OpenCL eff 0.58, model ~1.05 GB)
        let tok_s = estimate_decode_tokens_per_second(34.0, AccelBackend::OpenCl, 1_050_000_000, 512);
        assert!(tok_s > 18.0 && tok_s < 20.0);

        // Apple M4 (120 GB/s, Metal eff 0.72, model ~1.05 GB)
        let m4_tok_s = estimate_decode_tokens_per_second(120.0, AccelBackend::Metal, 1_050_000_000, 512);
        assert!(m4_tok_s > 80.0 && m4_tok_s < 85.0);

        // Zero bandwidth returns 0.0
        assert_eq!(estimate_decode_tokens_per_second(0.0, AccelBackend::Metal, 1_000_000_000, 512), 0.0);
    }
}
