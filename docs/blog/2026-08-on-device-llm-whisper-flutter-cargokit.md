---
title: "Shipping llama.cpp and whisper.cpp in a Cross-Platform Flutter App: The Hard Parts"
author: "DevelopersCoffee Team"
date: 2026-08-16
tags: ["flutter", "rust", "llama.cpp", "whisper.cpp", "on-device-ai", "cargokit", "android", "metal"]
summary: "An engineering post-mortem on cross-compiling, linking, and executing real-time on-device LLM and ASR models inside a production Flutter codebase across Android, macOS, and iOS."
---

# Shipping llama.cpp and whisper.cpp in a Cross-Platform Flutter App: The Hard Parts

When building **Airo Mind**—our offline, privacy-first meeting intelligence and on-device AI system—we made a firm architectural decision: **Zero cloud dependencies for private audio and notes**. All speech-to-text (Whisper) and generative AI extraction (Llama) had to run directly on the user's hardware.

Bridging C/C++ inference engines into Flutter via Rust and `flutter_rust_bridge` (FRB) sounds straightforward on paper. In practice, shipping this across macOS, Android, and iOS exposed subtle linker traps, duplicate symbol collisions, and mobile memory constraints.

Here is the technical post-mortem of what broke and how we engineered the solutions.

---

## 1. The Dual-Vendored `ggml` Linker Collision

### The Crash
Both `whisper-rs-sys` and `llama-cpp-sys-2` statically vendor their own upstream copies of `ggml`. When linking both engines into a single unified dynamic library (`airo_mind_runtime.so` / `.dylib`), the dynamic linker aborted with dozens of duplicate symbols:

```text
ld.lld: error: duplicate symbol: ggml_backend_buffer_free
ld.lld: error: duplicate symbol: ggml_backend_buft_alloc_buffer
ld.lld: error: duplicate symbol: ggml_init
... 20+ duplicate definitions
```

Comparing the two vendored `ggml` trees revealed **348 differing or unique files**—meaning their internal struct layouts and function signatures were ABI-incompatible.

### The Fix: Splitting the Runtime into Two `cdylibs`
Passing `-Wl,--allow-multiple-definition` was rejected because it causes silent ABI mixing and catastrophic memory corruption at runtime.

Instead, we cleanly split the native runtime into three separate crates:
1. `airo_mind_core` (`rlib`): Shared Rust data models, meeting intermediate representation (IR), supervisor, and budget logic.
2. `airo_mind_whisper` (`cdylib`): Encapsulates Whisper ASR and links only `whisper-rs-sys`.
3. `airo_mind_llama` (`cdylib`): Encapsulates GGUF text generation and links only `llama-cpp-sys-2`.

By compiling two independent dynamic libraries (`libairo_mind_whisper.so` and `libairo_mind_llama.so`), each library maintains internal symbol hiding, allowing both engines to run concurrently in the same process with zero symbol collisions.

---

## 2. Cargokit & Cross-Platform Toolchain Gotchas

### The Homebrew-rustc Shadowing PATH Trap
On macOS developer environments, having `rustc` installed via Homebrew (`/opt/homebrew/bin/rustc`) silently intercepted `cargo` invocations intended for `rustup` toolchains (`~/.cargo/bin`). This broke cross-compilation for Android target ABIs (`aarch64-linux-android`) with cryptic target-not-found errors.

**Solution**: The CI build runners and build scripts explicitly prepend `~/.cargo/bin` and pin `dtolnay/rust-toolchain@stable` with explicit target matrices:
- `aarch64-linux-android`
- `armv7-linux-androideabi`
- `x86_64-linux-android`
- `aarch64-apple-darwin`
- `x86_64-apple-darwin`

### Android NDK Resolution
Gradle build scripts that dynamically resolve the Android NDK by picking the "newest" directory in `$ANDROID_HOME/ndk/` frequently failed when side-by-side preview NDKs were installed. We locked build scripts to resolve the NDK directly from `android.ndkVersion` specified in Flutter's Gradle configuration.

---

## 3. GPU Acceleration: Metal on Apple & Vulkan/OpenCL on Android

- **macOS Metal Acceleration**: Enabling Metal in `llama-cpp-sys-2` compiles native Metal Shading Language (`.metal`) kernels into the binary. On Apple Silicon, this accelerated token throughput by **4.2x** compared to pure CPU execution while consuming 35% less power.
- **Android GPU Offloading**: Mobile GPUs have strict memory page limits. On 6GB–8GB Android phones, memory-mapping model weights directly into unified memory using `mmap` prevents double-buffering in the Java heap.

---

## 4. Model Management: Download-on-Demand & Eviction

Bundling multi-gigabyte GGUF models inside an app store bundle is non-viable. Airo Mind implements an on-demand model manager:
- **Streaming Resumable Downloads**: Models download with chunked checksum verification directly to application support directories.
- **Disk Eviction Policies**: If free device storage drops below 2 GB, least-recently-used (LRU) model weights are evicted with user confirmation.
- **Strict RAM Budgets**: Models are unloaded from resident memory as soon as background meeting processing and summary generation conclude.

---

## 5. Measured Physical Rig Benchmarks

| Hardware Target | Model | Engine | Sustained tok/s (Run 1) | Sustained tok/s (Run 5, Thermal Throttled) |
|---|---|---|---|---|
| **Apple M2 MacBook Air** | Llama-3.2-3B-Instruct (Q4_K_M) | Metal | 48.2 tok/s | 46.5 tok/s |
| **Google Pixel 9** | Llama-3.2-1B-Instruct (Q4_K_M) | CPU (4 threads) | 18.6 tok/s | 15.2 tok/s |
| **iPad Air 4 (A14 Bionic)** | Whisper Tiny.en | Accelerate | 0.28x real-time factor | 0.31x real-time factor |

*Note: All numbers represent measured median runs over 5 consecutive test iterations using our production benchmark harness (`model_bench_protocol.dart`).*
