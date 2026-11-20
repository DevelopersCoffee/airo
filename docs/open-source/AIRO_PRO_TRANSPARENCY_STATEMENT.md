# Public Statement: Airo Open-Core Architecture & Airo Pro Transparency

This document explicitly defines what exists in the public open-source repository versus the private `airo-pro` overlay, how the extension seam works, and our commitments to transparency.

---

## 1. What the Public Repository Is

The public [Airo repository](https://github.com/DevelopersCoffee/airo) is a **complete, buildable, and fully functional super app and media player**.
- It is **not** a crippled demo or trial.
- You can clone it, run `melos bootstrap`, and compile release binaries for Android (phone, tablet, Android TV), macOS, Linux, and Windows.
- All core user journeys—including bring-your-own-content IPTV playback, local time-grid EPG, local channel search, favorites, category reordering, local SQLite finance tracking (Coins), on-device AI routing, and local games—are fully functional directly from source with zero account requirements and zero paid subscriptions.

---

## 2. What the Private `airo-pro` Overlay Contains

In accordance with [ADR 0013](../adr/0013-airo-tv-open-core-boundary.md), Pro features sell **intelligence, scale, cross-device synchronization, and licensed enterprise enrichment—never basic playback or navigation-essential controls**.

| Feature Category | Public Repository (Community Edition) | Private `airo-pro` Overlay |
|---|---|---|
| **Media Playback** | Complete video playback, track selection, aspect ratio, HLS/M3U8 parsing, local EPG time grid. | Licensed codec optimizations, hardware-specific vendor player adaptations. |
| **Playlists & Sources** | Single and multi-source user imports (M3U, Xtream, Stalker, Jellyfin). | Multi-source failover automation, auto-refresh scheduling across distributed devices. |
| **Navigation & UI** | Cable-style EPG, Favorites, Recents, Channel Hiding, Custom Groups, D-pad TV UI. | MultiView (4-stream split-screen stage on TV), advanced custom layouts. |
| **Data & Sync** | 100% local encrypted storage (Drift/SQLite, Hive, secure storage). | Cross-device cloud sync, remote backup orchestration. |
| **AI & Intelligence** | On-device model routing, local GGUF/LiteRT completion seam, local transcription. | Proprietary prompt sets, fine-tuned meeting intelligence models, commercial API integrations. |
| **Personal Finance (Coins)** | Full local double-entry ledger, transaction tracking, offline analytics, budgets. | Cloud multi-device ledger sync, bank aggregator integrations. |

---

## 3. The Extension Seam: How It Works

The public repository connects to optional Pro extensions via a deliberate decoupling seam:
1. **`packages/airo_pro_bootstrap`**: The public repository ships a zero-dependency package containing stubbed registration methods (`registerProModules`, `createProviderOverrides`) and default `LaunchPromoEntitlements`.
2. **`packages/stubs/`**: Provides compile-time no-op implementations for proprietary or platform-restricted plugins.
3. **`pubspec_overrides.yaml`**: The private build pipeline introduces a same-named `packages/airo_pro_bootstrap` package that injects real commercial modules into Riverpod and navigation routing.
4. **Codebase Cleanliness**: The public repository never imports private packages or exposes hidden proprietary dependencies.

---

## 4. What the Public Build Can and Cannot Do

- **Can Do**:
  - Load unlimited user-provided M3U playlists and XMLTV feeds.
  - Watch live streams, browse full electronic program guides, and set local reminders.
  - Organize favorites, search channels, and customize category order.
  - Track personal finances offline in a secure local vault.
  - Run on-device GGUF inference and Whisper transcription where hardware allows.
- **Cannot Do (Without Pro Overlay)**:
  - Synchronize watch state, favorites, or financial transactions seamlessly across devices via Airo Cloud servers.
  - Access commercial licensed sports metadata desk feeds or automated poster enrichment services.
  - Render concurrent 4-way MultiView video players simultaneously on TV.

---

## 5. Licensing

- **Public Repository**: Released under the open-source [MIT License](../../LICENSE).
- **`airo-pro` Overlay**: Proprietary commercial software owned by DevelopersCoffee.

---

## 6. Pro Pricing and Entitlements Policy

- **Self-Hosted & Source Builds**: The public open-source build ships with `createEntitlements()` mapped to `LaunchPromoEntitlements()`. Every gated capability is enabled in source builds by default.
- **Store Distributions**: Managed app store releases (Google Play, iOS App Store) apply commercial subscription entitlements for cloud sync and enterprise modules to fund ongoing development.
- **Permanent Free Guarantee**: Features classified as navigation-essential (Favorites, Search, EPG time grid, local storage) will never be paywalled.

---

## 7. Version Correspondence & Release Verification

Every production store build lists its exact public commit hash and release tag:
- Published release artifacts and their exact Git commit SHAs are tracked in [`docs/release/`](../release/README.md) and [`CHANGELOG.md`](../../CHANGELOG.md).
- To verify that a store release matches public code, compare the build commit in the app Settings $\rightarrow$ About screen with the corresponding Git tag on GitHub.
