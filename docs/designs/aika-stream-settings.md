# Aika Stream settings — what to add

**Status:** Draft for /autoplan
**Date:** 2026-09-22
**Product:** Aika Stream (TV flavor `main_tv.dart` + phone compact of the same binary)
**Base:** `origin/main`

## Problem

Aika Stream already stores more preferences than Settings can change. Font size, captions, country, grid density, backup, and telemetry live in providers. Several of those never appear on the TV rail. Phone and TV also show different sections for the same product.

Users hunting "settings" on Android TV currently get Theme, Playback (aspect ratio only), Sources, Privacy, and About. That is a thin living-room control panel for a BYOC player.

## Premise

The next settings work should **surface persisted preferences that already exist**, then add one Accessibility rail section. Do not invent a new settings platform, parental PIN, ads opt-out, or decoder picker in the same packet.

## What already exists

TV rail (`TvSettingsScreen` + `iptvSettingsSections`): Theme, Playback (aspect fit), Sources, Privacy (QoE telemetry + delete local data), About.

Phone hub (`SettingsHubScreen`): Appearance, super-app Audio ducking, Playback (aspect + PiP + haptics + grid density), Country, Playlist URL, XMLTV URL, About. No Privacy. No Accessibility.

Providers with **no settings home**:

- `tvFontModeProvider` — standard / large / extra-large. Applied on `TvChannelGrid` only; live Library (`ChannelLibraryGrid`) does not watch it yet. Never listed in Settings.
- `captionPreferenceProvider` — captions on/off + language. Player applies only when enabled **and** a language code is saved. Never listed in Settings.

Providers with a **partial** home (phone or explorer dialog, not TV rail): country filter, channel grid density, explorer control-row visibility, backup/restore.

## Recommended catalog

### Slice 1 (this packet) — wire what we already persist

| Setting | Why | Where |
| --- | --- | --- |
| Text size | CV-008 already stores `TvFontMode`; sofa viewing needs a settings home | New TV **Accessibility** rail + phone playback/accessibility |
| Captions default | Same: `CaptionPreference` already reapplies on stream change | Same Accessibility section |
| Country | Shared `channelFiltersProvider`; TV rail omits it | TV rail Sources or its own section |
| Privacy on phone | Delete-local-data / telemetry already TV-only | Phone hub when `ShellId.tv` compact, and optionally mobile Aika Stream |
| Channel grid density | Already in phone Playback + explorer dialog | Stay phone-only. Do not mount on 10-foot Playback (`phoneGridColumns` is ignored above 600px) |

### Slice 2 — playback language defaults (needs player contract, not just UI)

Preferred audio language, persist last-selected audio track. CV-016 already asks for this. Captions language is Slice 1 because the provider exists; audio language does not have a settings store yet.

### Slice 3 — living-room extras (new product, later)

EPG timezone offset, resume last channel on launch, sleep timer on the TV binary, HTTP User-Agent / Referer at source level (`ChannelHeaders` already modeled on channels).

### Explicitly not now

- Household profiles / PIN / adult lock (CV-013 deferred).
- Ads personalization toggle (ads are phone-only, policy-gated, no current consent surface).
- Super-app "Smart Audio" ducking on TV (music-vs-games rules; not Aika Stream).
- Hardware decoder / buffer size / external player.
- Haptics on TV (motors are absent; phone picker already exists).
- Surf mode (CV-008 named it; no `surfMode` code exists).
- Cloud-synced settings.

## Approaches considered

1. **Surface existing providers through the shared `iptvSettingsSections` manifest** — chosen. One new section id (`accessibility`), flip `visibleForShells` for country/privacy, reuse widgets.
2. **New settings engine / remote-config / cloud prefs** — rejected. Local `SharedPreferences` is the current contract.
3. **Dump every explorer-dialog toggle onto the TV rail** — rejected. Explorer rows are Pixel compact chrome; Bravia Settings should stay living-room scale.

## Success

A Fire TV user can enlarge Library channel names and turn captions on from Settings without opening a stream. Captions On without a saved language stays honest (player no-ops until a language is picked in-player). A phone Aika Stream user can delete local data without Android app-info. Country filter is reachable from both shells. Audio ducking stays off compact Aika Stream.
