#![deny(unsafe_code)]
//! Standalone on-device text generation engine via llama.cpp.
//!
//! Extracted from `airo_mind_llama` (#2000) for cross-subapp reuse (e.g. VibeSync, Anya)
//! with zero dependency on Whisper, audio, meeting IR, or Flutter FFI bindings.

#[cfg(feature = "llama")]
mod llama;

#[cfg(feature = "llama")]
pub use llama::LlamaGenerationEngine;

// Re-exports so consumers don't need a direct dependency on airo_mind_core
#[cfg_attr(not(feature = "llama"), allow(unused_imports))]
pub(crate) use airo_mind_core::{budget, cancel, engine};

pub use airo_mind_core::{
    CancelToken, EngineError, GenerationChunk, GenerationEngine, GenerationRequest, ResourceBudget,
    ResourceRequest, RuntimeError, RuntimeStats, Supervisor,
};
