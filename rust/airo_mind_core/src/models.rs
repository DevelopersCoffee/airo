//! The Model Manager. `ADR-0018`, the part Milestone 2 needs.
//!
//! # Availability is a query, not a side effect
//!
//! `ADR-0018 §1`: the runtime asks for a **capability** — a task, a budget, a
//! minimum quality — and gets back a handle or a structured [`ModelUnavailable`]
//! naming what was missing. It never initiates a download and it never
//! distinguishes bundled from imported from downloaded.
//!
//! That inversion is what keeps *"never cloud required"* true in code rather
//! than in positioning, and it is why `ModelUnavailable` is an ordinary result
//! on an ordinary path rather than an error to log and swallow.
//!
//! # Bundled only, on purpose
//!
//! `ADR-0018 §7`: *"Milestone 2 ships bundled models. Import and download can
//! follow; the sequence matters because bundling is the only strategy that
//! proves the offline claim."* [`AcquisitionStrategy`] carries the other two so
//! the verification difference is written down where it will be read — an
//! imported model has **no signature to check**, and conflating that with a
//! downloaded one is the mistake §2 exists to prevent.
//!
//! # Not the Vault's revocation ledger
//!
//! `ADR-0018 §6`: model revocation is asset lifecycle. Sharing the Vault's
//! ledger would put application assets into the structure whose growth
//! `ADR-0017` spent a revision bounding.

use std::path::{Path, PathBuf};

use crate::digest::file_digest;

/// What a capability needs done. Not which file it wants.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ModelTask {
    Speech,
    Generation,
    Diarization,
}

/// `ADR-0018 §1`'s `minimum_quality`. Ordered worst to best.
///
/// Milestone 2 bundles one tier. The other two are declared because a caller
/// must be able to express "Draft is not good enough" today, so that shipping a
/// better model later is a registry row rather than an API change.
#[allow(dead_code)]
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ModelQuality {
    Draft,
    Standard,
    High,
}

/// Which speech a model can transcribe. `#1629`: Hindi+English code-switching
/// is a stated acceptance criterion, and whisper's `.en` weights are
/// architecturally incapable of it — not a quality gap, a hard `NoModelForTask`
/// for any language other than English. This is a dimension of the
/// requirement, not a quality tier: a multilingual model is not "better", it
/// serves a request an English-only model cannot serve at all.
///
/// Defaults to `EnglishOnly` so every existing caller (and the one bundled
/// model most devices will ever install) keeps today's behaviour without
/// writing `language: ModelLanguage::EnglishOnly` at every call site by hand —
/// they still do, explicitly, because `ModelRequirement` has no `Default` impl
/// of its own; this is what that explicit value is.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ModelLanguage {
    /// Whisper's `.en` weights. Smaller, faster, English transcription only.
    #[default]
    EnglishOnly,
    /// Whisper's multilingual weights (no `.en` suffix) — required for
    /// Hindi+English code-switching. Selecting this is issue #1664's job; this
    /// enum only makes the choice expressible and resolvable.
    Multilingual,
}

/// `ADR-0018 §2`. Present in full because the three are **not** interchangeable
/// and their verification must not be conflated.
#[allow(dead_code)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AcquisitionStrategy {
    /// Ships with the app. Digest pinned in source.
    Bundled,
    /// User-supplied. Digest recorded on import; there is no signature to
    /// check, and pretending otherwise is the §2 mistake.
    Imported,
    /// Fetched from a configured source. Signature **and** pinned digest.
    Downloaded,
    /// Pre-installed system runtime (e.g. Apple Foundation Models, zero-download).
    SystemFoundation,
}

/// A capability's request.
pub struct ModelRequirement {
    pub task: ModelTask,
    pub memory_budget_mb: u32,
    pub minimum_quality: ModelQuality,
    /// When set, caps the resolved tier — compact fallback uses `Some(Draft)` so
    /// a missing Sarvam pack does not keep selecting Standard generation.
    pub maximum_quality: Option<ModelQuality>,
    /// Only meaningful for `ModelTask::Speech`; a `Generation` requirement
    /// carries it because the field lives on the shared type, not because
    /// generation cares. `ModelLanguage::default()` (`EnglishOnly`) for every
    /// caller that has not asked otherwise.
    pub language: ModelLanguage,
}

/// File/batch transcription: highest quality tier that fits the memory budget.
pub fn speech_file_requirement(memory_budget_mb: u32, language: ModelLanguage) -> ModelRequirement {
    speech_final_requirement(
        memory_budget_mb,
        language,
        FinalProcessingProfile::MaximumQuality,
    )
}

/// User-facing final-transcript quality outcome mapped to model tiers.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FinalProcessingProfile {
    /// Fast / live-style tier — Draft only.
    Fast,
    /// Balanced — Standard when available.
    Balanced,
    /// Best local quality the device can sustain.
    MaximumQuality,
}

/// Final (non-live) transcription requirement. Accuracy dominates; hardware
/// caps are applied via [memory_budget_mb] and profile tier bounds.
pub fn speech_final_requirement(
    memory_budget_mb: u32,
    language: ModelLanguage,
    profile: FinalProcessingProfile,
) -> ModelRequirement {
    let (minimum_quality, maximum_quality) = match profile {
        FinalProcessingProfile::Fast => (ModelQuality::Draft, Some(ModelQuality::Draft)),
        FinalProcessingProfile::Balanced => (ModelQuality::Standard, Some(ModelQuality::Standard)),
        FinalProcessingProfile::MaximumQuality => (ModelQuality::Standard, None),
    };
    ModelRequirement {
        task: ModelTask::Speech,
        memory_budget_mb,
        minimum_quality,
        maximum_quality,
        language,
    }
}

/// Live sessions: interim cap at Draft until real-time-factor resolution lands
/// (design spec §6.7 option 1).
pub fn speech_live_requirement(memory_budget_mb: u32, language: ModelLanguage) -> ModelRequirement {
    ModelRequirement {
        task: ModelTask::Speech,
        memory_budget_mb,
        minimum_quality: ModelQuality::Draft,
        maximum_quality: Some(ModelQuality::Draft),
        language,
    }
}

/// Why no model could be resolved. Every variant names something actionable —
/// `ADR-0018 §1` requires the caller to be able to degrade, prompt or decline.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ModelUnavailable {
    /// Nothing in the registry serves this task at this quality at all.
    NoModelForTask,
    /// A model exists but the device cannot afford it.
    OverBudget { needs_mb: u32, budget_mb: u32 },
    /// Known, affordable, and not on disk. The commonest first-run state.
    NotInstalled {
        logical_id: String,
        file_name: String,
    },
    /// On disk and **not what was pinned**. Corruption, a truncated copy, or a
    /// substituted file — all three mean the same thing: do not load it.
    DigestMismatch { logical_id: String, found: String },
    /// `ADR-0018 §6`. Bad weights, a vulnerability, a withdrawn licence.
    Revoked { logical_id: String, reason: String },
}

impl std::fmt::Display for ModelUnavailable {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NoModelForTask => write!(f, "no model serves that task"),
            Self::OverBudget {
                needs_mb,
                budget_mb,
            } => write!(f, "model needs {needs_mb} MB, budget is {budget_mb} MB"),
            Self::NotInstalled {
                logical_id,
                file_name,
            } => write!(f, "{logical_id} is not installed (expected {file_name})"),
            Self::DigestMismatch { logical_id, found } => {
                write!(f, "{logical_id} does not match its pinned digest ({found})")
            }
            Self::Revoked { logical_id, reason } => {
                write!(f, "{logical_id} has been revoked: {reason}")
            }
        }
    }
}

impl std::error::Error for ModelUnavailable {}

/// A model that resolved.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResolvedModel {
    /// `ADR-0018 §4`: the **logical** identity, which is what gets recorded
    /// with generated content. Never the file name.
    pub logical_id: String,
    pub version: String,
    pub path: String,
    pub memory_mb: u32,
    pub strategy: AcquisitionStrategy,
}

/// Optional hardware acceleration companion artifact (e.g. CoreML `.mlmodelc` bundle).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CompanionArtifact {
    pub file_name: &'static str,
    pub is_directory: bool,
    pub size_bytes: u64,
    pub sha256: &'static str,
}

/// A registry entry. Static because a bundled model's digest is pinned **in
/// source** (`ADR-0018 §2`) — a digest read from a file beside the model is a
/// digest an attacker who replaced the model also controls.
struct Bundled {
    logical_id: &'static str,
    version: &'static str,
    task: ModelTask,
    quality: ModelQuality,
    /// `ModelLanguage::EnglishOnly` for every non-speech row too — the field
    /// is only consulted when `task == ModelTask::Speech`, but every entry
    /// states it rather than leaving it implicit.
    language: ModelLanguage,
    file_name: &'static str,
    /// Admission cost, not file size. What the Supervisor charges the budget.
    memory_mb: u32,
    size_bytes: u64,
    sha256: &'static str,
    /// Whether `required_files()` — the first-run "must install this" list —
    /// includes this row. `false` for a model that is only ever installed
    /// because a caller explicitly asked for it (`#1629`: shipping a second,
    /// larger speech model to every device by default would double the
    /// install size of the common English-only case for a capability most
    /// installs will never use).
    required_by_default: bool,
    /// Optional hardware-specific companion artifact (e.g. CoreML `.mlmodelc` encoder).
    companion_artifact: Option<CompanionArtifact>,
}

/// Everything Milestone 2 ships.
///
/// `ADR-0018 §5`: an update installs a new logical version alongside the old
/// and switches resolution. Adding a row is how that happens; nothing rewrites
/// a model file in place.
const REGISTRY: &[Bundled] = &[
    Bundled {
        logical_id: "airo.speech.compact",
        version: "1",
        task: ModelTask::Speech,
        quality: ModelQuality::Draft,
        language: ModelLanguage::EnglishOnly,
        file_name: "ggml-tiny.en.bin",
        memory_mb: 512,
        size_bytes: 77_704_715,
        sha256: "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f",
        required_by_default: true,
        companion_artifact: Some(CompanionArtifact {
            file_name: "ggml-tiny.en-encoder.mlmodelc",
            is_directory: true,
            size_bytes: 42_000_000,
            sha256: "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f_coreml",
        }),
    },
    // `#1629`: Hindi+English code-switching needs a multilingual model — the
    // `.en` weights above are architecturally incapable of it, not just lower
    // quality at it. Same quality tier and memory class as the English-only
    // row on purpose: this is the same model family's multilingual weights,
    // not an upgrade. `required_by_default: false` — installed only when a
    // caller resolves with `ModelLanguage::Multilingual` (issue #1664 is
    // where a user gets to ask for that), not pushed onto every device.
    Bundled {
        logical_id: "airo.speech.multilingual",
        version: "1",
        task: ModelTask::Speech,
        quality: ModelQuality::Draft,
        language: ModelLanguage::Multilingual,
        file_name: "ggml-tiny.bin",
        memory_mb: 512,
        size_bytes: 77_691_713,
        sha256: "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21",
        required_by_default: false,
        companion_artifact: Some(CompanionArtifact {
            file_name: "ggml-tiny-encoder.mlmodelc",
            is_directory: true,
            size_bytes: 42_000_000,
            sha256: "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21_coreml",
        }),
    },
    // Optional Standard-tier speech for long meetings — ~465 MB on disk, resolves
    // ahead of tiny when installed because `resolve` picks the highest quality
    // tier that fits the memory budget.
    Bundled {
        logical_id: "airo.speech.standard",
        version: "1",
        task: ModelTask::Speech,
        quality: ModelQuality::Standard,
        language: ModelLanguage::Multilingual,
        file_name: "ggml-small.bin",
        memory_mb: 1024,
        size_bytes: 487_601_967,
        sha256: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
        required_by_default: false,
        companion_artifact: None,
    },
    Bundled {
        logical_id: "airo.speech.standard.en",
        version: "1",
        task: ModelTask::Speech,
        quality: ModelQuality::Standard,
        language: ModelLanguage::EnglishOnly,
        file_name: "ggml-small.en.bin",
        memory_mb: 1024,
        size_bytes: 487_614_201,
        sha256: "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d",
        required_by_default: false,
        companion_artifact: None,
    },
    Bundled {
        logical_id: "airo.generation.compact",
        version: "1",
        task: ModelTask::Generation,
        quality: ModelQuality::Draft,
        language: ModelLanguage::EnglishOnly,
        file_name: "qwen2.5-0.5b-instruct-q4_k_m.gguf",
        memory_mb: 1024,
        size_bytes: 491_400_032,
        sha256: "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db",
        required_by_default: true,
        companion_artifact: None,
    },
    // Optional Indic generation (`mind_indic_intelligence` pro feature):
    // `sarvamai/sarvam-1` community GGUF, verified against bartowski pin.
    // `required_by_default: false` — desktop pro installs on demand; mobile
    // stays on Qwen unless the user explicitly downloads this pack.
    Bundled {
        logical_id: "airo.generation.indic.standard",
        version: "1",
        task: ModelTask::Generation,
        quality: ModelQuality::Standard,
        language: ModelLanguage::EnglishOnly,
        file_name: "sarvam-1-Q4_K_M.gguf",
        memory_mb: 3072,
        size_bytes: 1_547_736_928,
        sha256: "608cf36dc3f79d608a6d4f7c41c81e663bd919c44ac2d61af4029a0c2322c937",
        required_by_default: false,
        companion_artifact: None,
    },
    // Optional ECAPA speaker embedding weights for multi-speaker diarization.
    // File name is the on-disk install target; HF hosts `ecapa-speaker-v1.onnx`.
    Bundled {
        logical_id: "airo.diarization.ecapa",
        version: "1",
        task: ModelTask::Diarization,
        quality: ModelQuality::Standard,
        language: ModelLanguage::EnglishOnly,
        file_name: "ecapa_tdnn_tiny_int8.onnx",
        memory_mb: 256,
        size_bytes: 83_476_039,
        sha256: "f46380bbaeddb929fb3a10ab63a4b1877a50e3d1e5fdd55a1b618d5651d3f64e",
        required_by_default: false,
        companion_artifact: None,
    },
];

/// Resolves a requirement against what is installed.
///
/// `verify_digest` is the caller's call because the cost is not small: hashing
/// half a gigabyte takes about a second, which is fine on install and not fine
/// on every launch. The honest statement is that a full verification happens
/// when a model is installed, and a launch checks the cheap invariant — that
/// the file is still exactly the size that was pinned. A substitution that also
/// matches the byte count survives that check until the next install-time
/// verification, and that is the trade being made, not an oversight.
pub fn resolve(
    requirement: &ModelRequirement,
    models_dir: &Path,
    revocations: &[(String, String)],
    verify_digest: bool,
) -> Result<ResolvedModel, ModelUnavailable> {
    let mut candidates: Vec<&Bundled> = Vec::new();
    let mut over_budget: Option<&Bundled> = None;

    for entry in REGISTRY {
        if entry.task != requirement.task || entry.quality < requirement.minimum_quality {
            continue;
        }
        if requirement
            .maximum_quality
            .is_some_and(|max_quality| entry.quality > max_quality)
        {
            continue;
        }
        if entry.task == ModelTask::Speech && entry.language != requirement.language {
            continue;
        }
        if entry.memory_mb > requirement.memory_budget_mb {
            over_budget.get_or_insert(entry);
            continue;
        }
        candidates.push(entry);
    }

    if candidates.is_empty() {
        if let Some(big) = over_budget {
            return Err(ModelUnavailable::OverBudget {
                needs_mb: big.memory_mb,
                budget_mb: requirement.memory_budget_mb,
            });
        }
        return Err(ModelUnavailable::NoModelForTask);
    }

    candidates.sort_by_key(|b| std::cmp::Reverse(b.quality));

    let mut last_missing: Option<ModelUnavailable> = None;
    for entry in candidates {
        if let Some((_, reason)) = revocations.iter().find(|(id, _)| id == entry.logical_id) {
            return Err(ModelUnavailable::Revoked {
                logical_id: entry.logical_id.to_string(),
                reason: reason.clone(),
            });
        }

        let path: PathBuf = models_dir.join(entry.file_name);
        let metadata = match std::fs::metadata(&path) {
            Ok(metadata) => metadata,
            Err(_) => {
                last_missing = Some(ModelUnavailable::NotInstalled {
                    logical_id: entry.logical_id.to_string(),
                    file_name: entry.file_name.to_string(),
                });
                continue;
            }
        };

        if metadata.len() != entry.size_bytes {
            return Err(ModelUnavailable::DigestMismatch {
                logical_id: entry.logical_id.to_string(),
                found: format!("{} bytes, expected {}", metadata.len(), entry.size_bytes),
            });
        }

        if verify_digest {
            let found = file_digest(&path).map_err(|e| ModelUnavailable::DigestMismatch {
                logical_id: entry.logical_id.to_string(),
                found: format!("unreadable: {e}"),
            })?;
            if found != entry.sha256 {
                return Err(ModelUnavailable::DigestMismatch {
                    logical_id: entry.logical_id.to_string(),
                    found,
                });
            }
        }

        return Ok(ResolvedModel {
            logical_id: entry.logical_id.to_string(),
            version: entry.version.to_string(),
            path: path.to_string_lossy().into_owned(),
            memory_mb: entry.memory_mb,
            strategy: AcquisitionStrategy::Bundled,
        });
    }

    if let Some(err) = last_missing {
        return Err(err);
    }

    if let Some(big) = over_budget {
        return Err(ModelUnavailable::OverBudget {
            needs_mb: big.memory_mb,
            budget_mb: requirement.memory_budget_mb,
        });
    }

    Err(ModelUnavailable::NoModelForTask)
}

/// What the app must have on disk before first use. Named by **file**, because
/// installing is the one place a file name is legitimate — everything above
/// the Manager names a logical model (`ADR-0018 §4`).
///
/// Only `required_by_default` rows — a model that resolves solely because a
/// caller asked for a non-default dimension (`#1629`: `ModelLanguage::
/// Multilingual`) is not something every install should pay to download. See
/// `optional_files` for the rest of the catalog.
pub fn required_files() -> Vec<(String, u64, String)> {
    REGISTRY
        .iter()
        .filter(|e| e.required_by_default)
        .map(|e| (e.file_name.to_string(), e.size_bytes, e.sha256.to_string()))
        .collect()
}

/// Everything in the registry that is *not* installed by default — today,
/// just the multilingual speech model. Named files, same reasoning as
/// `required_files`: a caller offering "download Hindi+English support" needs
/// the file name and pinned size/digest to do it, and the Manager is where
/// that pin lives.
pub fn optional_files() -> Vec<(String, u64, String)> {
    REGISTRY
        .iter()
        .filter(|e| !e.required_by_default)
        .map(|e| (e.file_name.to_string(), e.size_bytes, e.sha256.to_string()))
        .collect()
}

/// Returns the companion artifact for a given model file name, if one is registered.
pub fn companion_for_file(file_name: &str) -> Option<CompanionArtifact> {
    REGISTRY
        .iter()
        .find(|e| e.file_name == file_name)
        .and_then(|e| e.companion_artifact)
}

/// Derives the expected CoreML companion `.mlmodelc` encoder bundle name for a Whisper model.
pub fn derive_coreml_companion_name(file_name: &str) -> String {
    let stem = if let Some(stripped) = file_name.strip_suffix(".bin") {
        stripped
    } else if let Some(stripped) = file_name.strip_suffix(".gguf") {
        stripped
    } else {
        file_name
    };
    format!("{stem}-encoder.mlmodelc")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("airo_models_{name}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    fn install(dir: &Path, entry: &Bundled, bytes: u64) {
        std::fs::write(dir.join(entry.file_name), vec![0u8; bytes as usize]).unwrap();
    }

    fn speech(budget: u32) -> ModelRequirement {
        ModelRequirement {
            task: ModelTask::Speech,
            memory_budget_mb: budget,
            minimum_quality: ModelQuality::Draft,
            maximum_quality: None,
            language: ModelLanguage::EnglishOnly,
        }
    }

    fn speech_language(budget: u32, language: ModelLanguage) -> ModelRequirement {
        ModelRequirement {
            language,
            ..speech(budget)
        }
    }

    #[test]
    fn speech_live_requirement_caps_at_draft() {
        let d = dir("live-cap");
        let compact = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.compact")
            .expect("compact speech row");
        let standard = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard.en")
            .expect("standard speech row");
        install(&d, compact, compact.size_bytes);
        install(&d, standard, standard.size_bytes);

        let resolved = resolve(
            &speech_live_requirement(4096, ModelLanguage::EnglishOnly),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.compact");
    }

    #[test]
    fn speech_file_requirement_prefers_higher_tier_when_installed() {
        let d = dir("file-tier");
        let compact = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.compact")
            .expect("compact speech row");
        let standard = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard.en")
            .expect("standard speech row");
        install(&d, compact, compact.size_bytes);
        install(&d, standard, standard.size_bytes);

        let resolved = resolve(
            &speech_file_requirement(4096, ModelLanguage::EnglishOnly),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.standard.en");
    }

    #[test]
    fn speech_final_fast_caps_at_draft() {
        let d = dir("final-fast");
        let compact = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.compact")
            .expect("compact speech row");
        let standard = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard.en")
            .expect("standard speech row");
        install(&d, compact, compact.size_bytes);
        install(&d, standard, standard.size_bytes);

        let resolved = resolve(
            &speech_final_requirement(
                4096,
                ModelLanguage::EnglishOnly,
                FinalProcessingProfile::Fast,
            ),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.compact");
    }

    #[test]
    fn speech_final_balanced_prefers_standard() {
        let d = dir("final-balanced");
        let compact = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.compact")
            .expect("compact speech row");
        let standard = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard.en")
            .expect("standard speech row");
        install(&d, compact, compact.size_bytes);
        install(&d, standard, standard.size_bytes);

        let resolved = resolve(
            &speech_final_requirement(
                4096,
                ModelLanguage::EnglishOnly,
                FinalProcessingProfile::Balanced,
            ),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.standard.en");
    }

    /// The first-run state, and the one `ADR-0018 §7` says the product must be
    /// able to explain.
    #[test]
    fn nothing_installed_names_what_is_missing() {
        let d = dir("empty");
        let err = resolve(&speech(4096), &d, &[], false).unwrap_err();
        assert_eq!(
            err,
            ModelUnavailable::NotInstalled {
                logical_id: "airo.speech.compact".into(),
                file_name: "ggml-tiny.en.bin".into(),
            }
        );
    }

    #[test]
    fn an_installed_model_resolves_to_its_logical_identity() {
        let d = dir("ok");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);

        let resolved = resolve(&speech(4096), &d, &[], false).unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.compact");
        assert_eq!(resolved.version, "1");
        assert_eq!(resolved.strategy, AcquisitionStrategy::Bundled);
        // ADR-0018 §4: nothing above the Manager names a file, but the Manager
        // must still hand one over.
        assert!(resolved.path.ends_with("ggml-tiny.en.bin"));
    }

    /// "Too big for this device" and "no such model" are different problems
    /// with different fixes, and the caller must be able to tell them apart.
    #[test]
    fn a_model_that_does_not_fit_says_so_rather_than_saying_it_is_missing() {
        let d = dir("budget");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);

        let err = resolve(&speech(64), &d, &[], false).unwrap_err();
        assert_eq!(
            err,
            ModelUnavailable::OverBudget {
                needs_mb: 512,
                budget_mb: 64
            }
        );
    }

    #[test]
    fn a_quality_nothing_provides_is_no_model_for_the_task() {
        let d = dir("quality");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);

        let err = resolve(
            &ModelRequirement {
                task: ModelTask::Speech,
                memory_budget_mb: 4096,
                minimum_quality: ModelQuality::High,
                maximum_quality: None,
                language: ModelLanguage::EnglishOnly,
            },
            &d,
            &[],
            false,
        )
        .unwrap_err();
        assert_eq!(err, ModelUnavailable::NoModelForTask);
    }

    /// A truncated copy is the common corruption. Catching it on size costs
    /// nothing and turns a confusing backend crash into a clear message.
    #[test]
    fn a_truncated_model_is_refused_before_any_hashing() {
        let d = dir("truncated");
        install(&d, &REGISTRY[0], 1024);

        let err = resolve(&speech(4096), &d, &[], false).unwrap_err();
        match err {
            ModelUnavailable::DigestMismatch { logical_id, found } => {
                assert_eq!(logical_id, "airo.speech.compact");
                assert!(found.contains("1024 bytes"), "{found}");
            }
            other => panic!("expected a size mismatch, got {other:?}"),
        }
    }

    /// The whole point of pinning: a file of exactly the right length whose
    /// contents are not what shipped must still be refused.
    #[test]
    fn a_substituted_model_of_the_right_size_fails_verification() {
        let d = dir("substituted");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);

        // Passes without verification -- this is the trade `resolve` documents.
        assert!(resolve(&speech(4096), &d, &[], false).is_ok());

        let err = resolve(&speech(4096), &d, &[], true).unwrap_err();
        match err {
            ModelUnavailable::DigestMismatch { logical_id, found } => {
                assert_eq!(logical_id, "airo.speech.compact");
                assert_ne!(found, REGISTRY[0].sha256);
            }
            other => panic!("expected a digest mismatch, got {other:?}"),
        }
    }

    /// `ADR-0018 §6`. A revoked model is unavailable from the next resolution,
    /// even though the file is present and intact.
    #[test]
    fn a_revoked_model_is_unavailable_even_when_installed() {
        let d = dir("revoked");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);

        let revocations = vec![(
            "airo.speech.compact".to_string(),
            "withdrawn licence".to_string(),
        )];
        let err = resolve(&speech(4096), &d, &revocations, false).unwrap_err();
        assert_eq!(
            err,
            ModelUnavailable::Revoked {
                logical_id: "airo.speech.compact".into(),
                reason: "withdrawn licence".into(),
            }
        );
    }

    /// Revocation is checked before the file is, so a revoked model that is
    /// also missing still reports the revocation -- the reason the user needs.
    #[test]
    fn revocation_outranks_absence() {
        let d = dir("revoked-missing");
        let revocations = vec![("airo.speech.compact".to_string(), "bad weights".to_string())];
        assert!(matches!(
            resolve(&speech(4096), &d, &revocations, false),
            Err(ModelUnavailable::Revoked { .. })
        ));
    }

    #[test]
    fn every_registry_entry_pins_a_full_length_digest() {
        for entry in REGISTRY {
            assert_eq!(
                entry.sha256.len(),
                64,
                "{} has a malformed digest",
                entry.logical_id
            );
            assert!(entry.sha256.chars().all(|c| c.is_ascii_hexdigit()));
            assert!(entry.size_bytes > 0, "{} has no size", entry.logical_id);
        }
    }

    #[test]
    fn required_files_lists_only_what_every_install_needs_by_default() {
        let files = required_files();
        assert!(files.iter().any(|(n, _, _)| n == "ggml-tiny.en.bin"));
        assert!(files
            .iter()
            .any(|(n, _, _)| n == "qwen2.5-0.5b-instruct-q4_k_m.gguf"));
        // `#1629`: the multilingual model is selectable, not force-installed —
        // a device that only ever needs English pays for one speech model, not
        // two.
        assert!(!files.iter().any(|(n, _, _)| n == "ggml-tiny.bin"));
    }

    #[test]
    fn optional_files_holds_the_multilingual_model_and_nothing_required() {
        let files = optional_files();
        assert!(files.iter().any(|(n, _, _)| n == "ggml-tiny.bin"));
        assert!(files.iter().any(|(n, _, _)| n == "ggml-small.bin"));
        assert!(files.iter().any(|(n, _, _)| n == "ggml-small.en.bin"));
        assert!(files.iter().any(|(n, _, _)| n == "sarvam-1-Q4_K_M.gguf"));
        assert!(files
            .iter()
            .any(|(n, _, _)| n == "ecapa_tdnn_tiny_int8.onnx"));
        let required = required_files();
        assert!(
            files
                .iter()
                .all(|(n, _, _)| !required.iter().any(|(r, _, _)| r == n)),
            "a file must not be both required and optional"
        );
    }

    #[test]
    fn a_standard_generation_requirement_resolves_sarvam_when_installed() {
        let entry = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.generation.indic.standard")
            .expect("indic generation row");
        let d = dir("indic-gen");
        install(&d, entry, entry.size_bytes);

        let resolved = resolve(
            &ModelRequirement {
                task: ModelTask::Generation,
                memory_budget_mb: 4096,
                minimum_quality: ModelQuality::Standard,
                maximum_quality: None,
                language: ModelLanguage::EnglishOnly,
            },
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.generation.indic.standard");
    }

    #[test]
    fn draft_cap_resolves_qwen_when_sarvam_is_missing() {
        let qwen = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.generation.compact")
            .expect("compact generation row");
        let d = dir("qwen-only");
        install(&d, qwen, qwen.size_bytes);

        let resolved = resolve(
            &ModelRequirement {
                task: ModelTask::Generation,
                memory_budget_mb: 4096,
                minimum_quality: ModelQuality::Draft,
                maximum_quality: Some(ModelQuality::Draft),
                language: ModelLanguage::EnglishOnly,
            },
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.generation.compact");
    }

    /// `#1629`: Hindi+English code-switching cannot work with the English-only
    /// bundled model. A caller that asks for `Multilingual` must resolve to
    /// the multilingual row, not the `.en` one — this is the mechanism issue
    /// #1664's language control sits on top of.
    #[test]
    fn a_multilingual_requirement_resolves_the_multilingual_model_not_the_english_only_one() {
        let entry = REGISTRY
            .iter()
            .find(|e| e.language == ModelLanguage::Multilingual)
            .expect("a multilingual speech row must exist in the registry");
        let d = dir("multilingual");
        install(&d, entry, entry.size_bytes);

        let resolved = resolve(
            &speech_language(4096, ModelLanguage::Multilingual),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.multilingual");
        assert!(resolved.path.ends_with("ggml-tiny.bin"));
        assert!(!resolved.path.ends_with("ggml-tiny.en.bin"));
    }

    /// The default (`EnglishOnly`) requirement must keep resolving the `.en`
    /// model even once a multilingual row exists in the registry and is
    /// installed alongside it — adding a language dimension must not change
    /// which model an unmodified caller gets.
    #[test]
    fn an_english_only_requirement_ignores_an_installed_multilingual_model() {
        let d = dir("multilingual-present");
        install(&d, &REGISTRY[0], REGISTRY[0].size_bytes);
        let multilingual = REGISTRY
            .iter()
            .find(|e| e.language == ModelLanguage::Multilingual)
            .unwrap();
        install(&d, multilingual, multilingual.size_bytes);

        let resolved = resolve(&speech(4096), &d, &[], false).unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.compact");
    }

    #[test]
    fn standard_speech_resolves_small_when_installed() {
        let entry = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard")
            .expect("standard multilingual speech row");
        let d = dir("speech-standard");
        install(&d, entry, entry.size_bytes);

        let resolved = resolve(
            &speech_language(4096, ModelLanguage::Multilingual),
            &d,
            &[],
            false,
        )
        .unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.standard");
        assert!(resolved.path.ends_with("ggml-small.bin"));
    }

    #[test]
    fn standard_english_speech_resolves_small_en_when_installed() {
        let entry = REGISTRY
            .iter()
            .find(|e| e.logical_id == "airo.speech.standard.en")
            .expect("standard english speech row");
        let d = dir("speech-standard-en");
        install(&d, entry, entry.size_bytes);

        let resolved = resolve(&speech(4096), &d, &[], false).unwrap();
        assert_eq!(resolved.logical_id, "airo.speech.standard.en");
        assert!(resolved.path.ends_with("ggml-small.en.bin"));
    }

    /// Asking for a language nothing installed serves reports `NotInstalled`
    /// for the multilingual file, not a silent English-only fallback — a
    /// fallback here would make the language request a no-op.
    #[test]
    fn a_multilingual_requirement_with_nothing_installed_names_the_multilingual_file() {
        let d = dir("multilingual-missing");
        let err = resolve(
            &speech_language(4096, ModelLanguage::Multilingual),
            &d,
            &[],
            false,
        )
        .unwrap_err();
        assert_eq!(
            err,
            ModelUnavailable::NotInstalled {
                logical_id: "airo.speech.multilingual".into(),
                file_name: "ggml-tiny.bin".into(),
            }
        );
    }

    #[test]
    fn companion_artifact_resolution_and_derivation() {
        let companion = companion_for_file("ggml-tiny.en.bin").expect("tiny.en companion");
        assert_eq!(companion.file_name, "ggml-tiny.en-encoder.mlmodelc");
        assert!(companion.is_directory);
        assert_eq!(
            derive_coreml_companion_name("ggml-tiny.en.bin"),
            "ggml-tiny.en-encoder.mlmodelc"
        );
        assert_eq!(
            derive_coreml_companion_name("ggml-small.bin"),
            "ggml-small-encoder.mlmodelc"
        );
        assert!(companion_for_file("qwen2.5-0.5b-instruct-q4_k_m.gguf").is_none());
    }
}
