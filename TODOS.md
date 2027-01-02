# TODOS

## IPTV browse

### TV library live peek (PR2)

**What:** One muted Mini Guide-style live overlay on the focused ChannelLibraryGrid tile, behind `browseGridTvPeekEnabled` (default off).

**Why:** Now-playing text (PR1) answers "what's on?" when EPG exists. Peek is the glimpse when listings are missing — the original experiment.

**Context:** Spec: `docs/designs/browse-grid-live-preview.md`. Do not put `AndroidView` in recycled sliver cells; overlay the focused thumbnail rect, `IgnorePointer`, await stop/dispose before Watch, null out `focusPlayDelay` while the flag is on, amend TV 19 so Library may hold Mini Guide's muted session class. Qualify on Fire TV before default-on.

**Effort:** L
**Priority:** P2
**Depends on:** PR1 now-playing titles merged (`docs/superpowers/plans/2026-09-19-browse-grid-now-playing-pr1.md`)

## Completed
