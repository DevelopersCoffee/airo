# TODOS

## IPTV browse

### TV library live peek (PR2)

**What:** One muted Mini Guide-style live overlay on the focused ChannelLibraryGrid tile, behind `browseGridTvPeekEnabled` (default off).

**Why:** Now-playing text (PR1) answers "what's on?" when EPG exists. Peek is the glimpse when listings are missing — the original experiment.

**Context:** Spec: `docs/designs/browse-grid-live-preview.md`. Do not put `AndroidView` in recycled sliver cells; overlay the focused thumbnail rect, `IgnorePointer`, await stop/dispose before Watch, null out `focusPlayDelay` while the flag is on, amend TV 19 so Library may hold Mini Guide's muted session class. Qualify on Fire TV before default-on.

**Effort:** L
**Priority:** P2
**Depends on:** PR1 now-playing titles merged (`docs/superpowers/plans/2026-09-19-browse-grid-now-playing-pr1.md`)

## Aika Stream settings (deferred from Slice 1)

### Preferred audio / caption language (CV-016)

**What:** Persist a preferred audio and caption language once player track lists are stable, and pick matching tracks on the next stream.

**Why:** Settings Off/On without a language still no-ops when `languageCode` is null. Sofa users who never opened the in-player track list get no captions.

**Context:** Slice 1 keeps `_applyCaptionPreferenceIfNeeded` as `enabled && languageCode != null`. Do not invent a world language catalog. Reuse the in-player track list.

**Effort:** L
**Priority:** P2
**Depends on:** Slice 1 Accessibility Off/On shipped

### Resume last live channel + sleep timer on TV

**What:** Cold-start the TV binary on the last live channel, and expose sleep timer on that binary (`sleepTimerProvider` is phone `app_shell` today).

**Why:** Living-room session, not Settings completeness. Highest remaining sofa gap after Slice 1.

**Context:** Plan follow-ups 3–4. Qualify on Fire TV. Do not fold into Slice 1.

**Effort:** L
**Priority:** P2
**Depends on:** Slice 1 Settings home

### EPG timezone offset

**What:** Offset XMLTV times that are not in the device zone.

**Why:** Guide times lie for playlists whose XMLTV is UTC or a foreign zone.

**Context:** May need an `airo_epg` ICAST bump. Out of Slice 1.

**Effort:** M
**Priority:** P3
**Depends on:** None

### Per-source HTTP User-Agent / Referer editor

**What:** UI to edit `ChannelHeaders` already on `IPTVChannel`.

**Why:** Some providers 403 without a browser UA. Power-user, not sofa.

**Effort:** M
**Priority:** P3
**Depends on:** None

### TV-safe backup / restore

**What:** Replace stubbed TV `file_picker` so backup is not trapped on the explorer dialog.

**Why:** Fire TV has no usable file picker path today.

**Effort:** L
**Priority:** P3
**Depends on:** TV-safe export path

### Caption appearance (size / color)

**What:** Caption style beyond Off/On.

**Why:** Some users cannot read default subtitles. After CV-016.

**Effort:** M
**Priority:** P3
**Depends on:** CV-016 language persist

### Ads consent toggle if Play requires it

**What:** Revisit ads personalization / AdMob opt-out only if Play policy requires a toggle.

**Why:** Explicitly out of Slice 1. Do not add a placebo ads setting.

**Effort:** M
**Priority:** P3
**Depends on:** Play policy check

## Completed
