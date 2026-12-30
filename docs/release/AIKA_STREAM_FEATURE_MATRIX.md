# Aika Stream Feature Matrix

Current public release: [`v0.0.6`](https://github.com/DevelopersCoffee/airo/releases/tag/v0.0.6).
Next candidate: [`v0.0.7`](./AIRO_v0.0.7.md) (prepared, not tagged).

| Feature | Status | Notes |
| --- | --- | --- |
| M3U playlists | Supported | User supplies authorized playlist URLs. |
| M3U8 streams | Supported | Playback depends on the stream URL and codec support on the device. |
| Local channel and guide search | Supported | Deterministic search across user-imported channels and available XMLTV guide data; no cloud or LLM query is required. |
| Android TV | Supported | Package `com.developerscoffee.tv.midas`; Leanback launcher enabled. |
| Pixel/mobile fallback | Supported | Used for smoke testing and responsive layout coverage. |
| Chromecast controls | Supported | Discovery, play, pause, stop, reload, new session, volume. |
| Haptic feedback | Phone/tablet + Cast remote | Light tick on every tapped control; semantic play/pause, channel step, favorite, error, Cast connect/volume. TV silent. |
| Favorites | Supported | Mark/unmark channels from browse and player flows; stored locally. |
| XMLTV guide | Supported | User-pasted XMLTV wins. Otherwise a Settings/browse country pick downloads one country gzip. World dumps are rejected. |
| Smart playlists and canonical channels | Supported | Local filtering and canonical identity matching help preserve personal organization across imports. |
| Provider add-flows | Supported | User-authorized Xtream, Stalker, Jellyfin, and M3U sources. |
| Unified live playlist merge | Under qualification | M3U, Xtream, and Stalker live sources merge into one browse list in 0.0.7; device evidence is still being gathered. |
| Channel health warmup | Supported | Visible channels are warmed with bounded async stream checks so unavailable streams can be signaled before playback. |
| Picture-in-picture | Under qualification | Video-only PiP layout is test-covered; full device evidence is still being gathered. |
| Phone-hosted TV streaming | Under qualification | Debug entry point and protocol tests exist; real phone-to-receiver dogfood is not yet complete. |
| Recording | Not supported | No recording or DVR storage. |
| AI Search | Planned | Local search is intentionally deterministic in this release. |
| Cloud playlists | Not supported | Playlists stay local unless users load a remote URL directly. |
| Split Screen / MultiView layouts | Supported on Android TV | One, side by side, and 2×2. Two-pane snaps 5/50/95 with an overlay hairline handle and equal-power mix. User-supplied streams only. |
| Bundled channels | Not supported | Aika Stream does not provide IPTV content. |
