# IPTV Player Parity Gaps — Triage, Sizing & Ownership Matrix

> Issue reference: #1955
> Council governance: `docs/agents/COUNCIL.md`
> Date: 2026-11-20

## Executive Summary

A comprehensive feature-parity audit evaluated `packages/feature_iptv`, `platform_player`, `core_ui`, `core_entitlements`, and `platform_downloads` against standard modern IPTV client capabilities across phone, tablet, and TV (`main_tv.dart` / `tv_router.dart`). 

This document triages each identified gap, sizes effort according to council complexity budgets, assigns council module ownership, and establishes concrete product decisions for TV-vs-phone platform differentiation.

---

## 1. Feature Gaps Triage & Sizing Matrix

| # | Gap Feature | Scope / Behavior | Sizing | Target Milestone | Council Owner | Impacted Packages |
|---|---|---|:---:|:---:|---|---|
| **1** | **Subtitle & Audio Delay Sync** | Real-time offset calibration (±5000ms in 50ms increments) for live/VOD streams with audio/sub desync. | **S** (3–5 d) | Milestone 25 | `Playback Architect` | `platform_player`, `feature_iptv` |
| **2** | **4K / HDR Capability Surfacing** | Visual badges (4K, HDR10, HLG, Dolby Vision) in channel info and player HUD based on video track probe. | **S** (2–3 d) | Milestone 25 | `Playback Architect` | `platform_player`, `feature_iptv` |
| **3** | **Incognito Mode** | Ephemeral watch session: disables `recently_watched` recording, hides adult/private channels from search indexing. | **S** (3–5 d) | Milestone 25 | `Media Intelligence Architect` | `platform_history`, `feature_iptv` |
| **4** | **Chapter Navigation** | Extraction of chapter markers from MP4/MKV VOD streams & HLS `EXT-X-DATERANGE`; timeline scrubbing markers. | **M** (1–2 w) | Milestone 26 | `Playback Architect` | `platform_player`, `core_ui` |
| **5** | **App Lock (PIN & Biometrics)** | Security barrier on app launch / foregrounding via `local_auth` (FaceID, Fingerprint, 4-digit PIN fallback). | **M** (1–2 w) | Milestone 26 | `Chief Security Officer` | `core_auth`, `app/` |
| **6** | **Home Screen Customization** | User-controlled section reordering, row toggle (Continue Watching, Favorites, Recents, Trending), density. | **M** (1–2 w) | Milestone 26 | `TV Experience Architect`, `Flutter Architect` | `feature_iptv`, `core_ui` |
| **7** | **iPad & Windowed Responsive Layout** | Adaptive split-pane layout for tablets/foldables (guide/channel list alongside persistent playback window). | **M** (1–2 w) | Milestone 26 | `Flutter Architect` | `feature_iptv`, `core_ui` |
| **8** | **Family Profiles & Content Gating** | Multi-profile support with parental PIN, category whitelisting/blacklisting, and kids mode UI skin. | **L** (2–3 w) | Milestone 26 | `Media Intelligence Architect`, `Chief Security Officer` | `feature_iptv`, `core_auth`, `core_domain` |
| **9** | **Cross-Device Continue Watching Sync** | CRDT-based delta sync for playback progress records across mobile, desktop, and TV via edge storage. | **L** (2–3 w) | Milestone 26 | `Edge Architect` | `core_watch_progress`, `core_orchestration_storage` |

---

## 2. Product Decisions: TV vs Phone Platform Boundaries

Several features exist on phone but are deliberately disabled or omitted on TV (`iptv_screen.dart: showPictureInPicture: !widget.tenFootMode`):

### 1. Picture-in-Picture (PiP)
- **Decision:** **Phone-only for V1/V2; defer TV PiP.**
- **Rationale:** Android TV PiP requires a dedicated multi-window stack, remote focus interception, and creates heavy GPU/RAM overhead on low-end 1 GB Fire TV sticks. Sofa consumption naturally favors fullscreen focus.

### 2. Cast Device Picker UI
- **Decision:** **Phone-only sender UI; TV operates exclusively as a Cast Receiver.**
- **Rationale:** Showing a "Cast to Device" picker on a TV is an anti-pattern. TV is the target endpoint, which already functions via `realIptvCastControllerOverride()` and dial protocol discovery.

### 3. Background Offline Downloads
- **Decision:** **Phone/Tablet-only; omit from TV flavor.**
- **Rationale:** Android TV devices typically ship with 4–8 GB total internal storage (often <1.5 GB user-accessible), with volatile external USB mount behaviors. Adding `platform_downloads` to TV introduces storage depletion risks and background service kill issues.

---

## 3. Implementation Phasing

```mermaid
flowchart TD
    subgraph Milestone 25 - Player Polish
        G1[Audio/Sub Delay Sync]
        G2[4K/HDR Badging]
        G3[Incognito Mode]
    end

    subgraph Milestone 26 - Profiles & Ecosystem
        G4[Chapter Navigation]
        G5[App Lock / PIN]
        G6[Home Customization]
        G7[iPad Responsive Layout]
        G8[Family Profiles]
        G9[Cross-Device Progress Sync]
    end

    Milestone 25 --> Milestone 26
```

### Milestone 25 Scope (Fast-follow Quick Wins):
1. **Audio/Subtitle Delay Calibration:** Player overlay slider (`-2000ms` to `+2000ms`) adjusting `platform_player` track synchronization timestamps.
2. **4K/HDR Stream Detection:** Metadata probe in `AiroPlaybackEngine` surfacing resolution and color transfer characteristics.
3. **Incognito Toggle:** Quick-settings toggle that passes `writeHistory: false` into `RecentlyWatchedRecorder`.

### Milestone 26 Scope (Structural Enhancements):
1. Dedicated Child Issues for Family Profiles & Parental Pin.
2. Cross-Device Sync implementation leveraging `core_orchestration_storage`.
3. Tablet / Windowed presentation layout for large screen mobile/desktop.
