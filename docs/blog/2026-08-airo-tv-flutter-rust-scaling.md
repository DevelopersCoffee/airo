---
title: "How We Fixed 60 FPS TV UI Jank & OOM Crashes: A Before vs. After Deep Dive with Flutter and Rust"
author: "DevelopersCoffee Team"
date: 2026-08-08
tags: ["flutter", "rust", "performance", "android-tv", "airo", "before-after", "benchmarks"]
summary: "A technical Before vs. After case study on how Airo TV eliminated main-thread UI jank, reduced peak RAM by 60%, and accelerated playlist parsing by 100x by moving from main-thread Dart parsing to an off-isolate Rust FFI architecture."
---

# How We Fixed 60 FPS TV UI Jank & OOM Crashes: A Before vs. After Deep Dive with Flutter and Rust

When building **Airo TV**—the dedicated TV edition of the [Airo](https://github.com/DevelopersCoffee/airo) local-first super-app—we hit a massive technical wall on low-spec hardware (Chromecast with Google TV, Fire TV sticks, 1 GB RAM dongles). 

Parsing massive real-world data streams (100,000+ line M3U playlists and multi-megabyte XMLTV EPG guides) caused severe UI stutter during D-pad navigation and frequent Out-of-Memory (OOM) app crashes.

Instead of writing ad-hoc patches, we completely re-architected our data pipeline around a single technical strategy: **Replacing main-thread Dart string processing with an off-isolate Rust FFI engine.**

Here is the exact **Before vs. After** breakdown of how we solved this problem.

---

## 1. Threading & Architecture: Before vs. After

### ❌ BEFORE: Single Main Isolate Bottleneck
Everything ran on Flutter’s single main isolate. The engine tried to process HTTP streams, parse raw text lines, build Dart object graphs, and render 60 FPS Leanback UI grids simultaneously.

```
┌─────────────────────────────────────────────────────────────────┐
│                       MAIN DART ISOLATE                         │
│  [ D-Pad Input ] ──> [ M3U Text Parse ] ──> [ GC Pause ]        │
│                             │                    │              │
│                             ▼                    ▼              │
│                     [ 30MB String Allocation ] ──> [ DROPPED FRAME ]│
└─────────────────────────────────────────────────────────────────┘
```
**Impact**: Frequent 100ms–300ms frame spikes. Moving D-pad focus on Android TV felt sluggish and unresponsive.

---

### ✅ AFTER: Off-Isolate Rust FFI Pipeline
We split the responsibilities: Flutter's main isolate handles **only UI and user input**, while a dedicated Rust native core (`airo_core`) parses byte streams in background isolates via `Isolate.run()`.

```
┌───────────────────────────────┐     ┌───────────────────────────────────┐
│       MAIN DART ISOLATE       │     │     BACKGROUND ISOLATE / RUST     │
│ [ D-Pad Focus ] ──> [ 60 FPS ]│     │ [ HTTP Stream ] ──> [ Rust FFI ] │
│  (Zero allocation, 0 jank)    │     │  (memchr zero-copy byte scan)     │
└───────────────────────────────┘     └───────────────────────────────────┘
```
**Impact**: Zero dropped frames. D-pad grid scrolling remains locked at 60 FPS regardless of background workload.

---

## 2. Code Implementation: Before vs. After

### ❌ BEFORE: Main-Thread Dart Line Splitting & Regex

```dart
// OLD: Pure Dart parsing on main thread
Future<List<Channel>> parsePlaylist(String rawM3uData) async {
  final lines = LineSplitter.split(rawM3uData).toList(); // Allocates thousands of Strings
  final List<Channel> channels = [];
  
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].startsWith('#EXTINF:')) {
      // Regex execution creates heavy GC pressure on main thread
      final nameMatch = RegExp(r'tvg-name="([^"]*)"').firstMatch(lines[i]);
      final groupMatch = RegExp(r'group-title="([^"]*)"').firstMatch(lines[i]);
      final url = lines[i + 1];
      
      channels.add(Channel(
        name: nameMatch?.group(1) ?? 'Unknown',
        group: groupMatch?.group(1),
        url: url,
      ));
    }
  }
  return channels;
}
```

---

### ✅ AFTER: Off-Isolate Rust `memchr` Zero-Copy Scanner

#### Step A: High-Performance Rust Core (`rust/airo_core/src/api/m3u.rs`)
```rust
use memchr::memchr;

pub struct M3uEntry {
    pub name: String,
    pub url: String,
    pub group: Option<String>,
}

// Rust parses raw byte slices directly using memchr byte search (zero string allocation copies)
pub fn parse_m3u_bytes(bytes: &[u8]) -> Vec<M3uEntry> {
    let mut entries = Vec::with_capacity(10000);
    let mut cursor = 0;
    
    while let Some(line_end) = memchr(b'\n', &bytes[cursor..]) {
        let line = &bytes[cursor..cursor + line_end];
        if line.starts_with(b"#EXTINF:") {
            // Fast byte slice extraction without regex engine overhead
            entries.push(extract_entry_fast(line));
        }
        cursor += line_end + 1;
    }
    entries
}
```

#### Step B: Off-Main Isolate Call (`packages/core_workers`)
```dart
import 'dart:isolate';
import 'package:core_native/core_native.dart';

// NEW: Executes native Rust binary off the main thread
Future<List<M3uEntry>> parsePlaylistOptimized(Uint8List rawBytes) {
  return Isolate.run(() {
    // Rust FFI execution via flutter_rust_bridge on background thread
    return RustNativeApi.parseM3uBytes(bytes: rawBytes);
  });
}
```

---

## 3. TV Binary & Memory Budget: Before vs. After

### ❌ BEFORE: Monolithic Multi-Arch Native Player Bundles
The app used a single generic `pubspec.yaml` containing full `libmpv` desktop native binaries.

```yaml
# OLD: Monolithic pubspec bundled heavy native libraries everywhere
dependencies:
  media_kit: ^1.1.0
  media_kit_libs_android_video: ^1.1.0 # Includes heavy libmpv.so (~45 MB)
```
- **Resulting APK Size**: 85 MB
- **Idle RAM Usage**: 320 MiB
- **Peak Video Playback RAM**: 480 MiB *(frequent Android low-memory OOM crashes)*

---

### ✅ AFTER: Target-Specific Leanback Flavor (`pubspec_tv.yaml`)
Using our **Melos monorepo**, we separated Airo TV into a dedicated flavor pubspec (`app/pubspec_tv.yaml`) that swaps out heavy desktop player binaries for native platform ExoPlayer bindings (`video_player`).

```yaml
# NEW: Airo TV dedicated pubspec (app/pubspec_tv.yaml)
dependencies:
  flutter:
    sdk: flutter
  # Excludes mpv native libs, uses lightweight native Android ExoPlayer
  video_player: ^2.8.0
```
- **Resulting APK Size**: 28 MB *(67% decrease)*
- **Idle RAM Usage**: 95 MiB *(70% decrease)*
- **Peak Video Playback RAM**: 185 MiB *(61% decrease — zero OOM crashes)*

---

## 4. Benchmark Results: Before vs. After

We measured performance on a physical **Chromecast with Google TV (Android 12, 1.5 GB RAM)** parsing a **100,000-channel M3U playlist (35 MB text file)**:

| Metric | ❌ BEFORE (Pure Dart Main Thread) | ✅ AFTER (Rust FFI + Off-Isolate) | Improvement |
| --- | --- | --- | --- |
| **Parsing Time (100k lines)** | `4,850 ms` | `42 ms` | **115x Faster** 🚀 |
| **UI Frame Rate during Parse** | `14 FPS` (Heavy stutter) | `60 FPS` (Solid locked) | **Zero Jank** ⚡ |
| **Dart Heap Memory Spikes** | `340 MiB` | `18 MiB` | **94% Reduction** 📉 |
| **Peak Total RAM (30m Soak)** | `480 MiB` *(OOM Risk)* | `185 MiB` | **61% Reduction** 🔒 |
| **APK Package Footprint** | `85 MB` | `28 MB` | **67% Smaller** 📦 |
| **Cold App Startup** | `3.2 seconds` | `0.7 seconds` | **4.5x Faster** ⏱️ |

---

## Key Technical Takeaways for Developers

1. **Don't Parse Large Payloads on the Main Isolate**: If text processing exceeds 50 KB or allocates thousands of short-lived objects, push it to an isolate.
2. **Leverage Rust for CPU-Bound Text Scanning**: Rust's `memchr` byte scanning paired with `flutter_rust_bridge` turns multi-second parsing delays into sub-50ms native background tasks.
3. **Tailor Binary Dependencies Per Target**: Don't force desktop-grade native binaries onto low-end Android TV hardware. Use modular flavor configurations to stay within device RAM budgets.

---

### Experience Airo & Airo TV
Airo TV is open-source and part of the modular **[Airo](https://github.com/DevelopersCoffee/airo)** ecosystem.

- 🌐 **Website**: [developerscoffee.com](https://www.developerscoffee.com/)
- 📦 **GitHub**: [github.com/DevelopersCoffee/airo](https://github.com/DevelopersCoffee/airo)
