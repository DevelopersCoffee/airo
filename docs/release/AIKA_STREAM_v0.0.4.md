# Aika Stream v0.0.4

Aika Stream v0.0.4 gives the TV app a sharper full-screen look, starts channels
in higher quality, and stops the sound when you leave a channel.

## Highlights

- TV home with a row per category, a search bar, and a live preview.
- Up or Down while watching opens similar channels and every category.
- New TV home that uses the whole screen, with a header for the selected channel.
- Channel logos are shown whole and are no longer stretched or cropped.
- Placeholders, fades and a progress bar replace bare spinners.
- Back and Home stop playback and its sound.
- Play `versionName` **0.0.4**, `versionCode` **32**. Do not reuse 26-31.

## New Features

- Category rows on Home, each with View all, plus the viewer's country.
- Search bar on Home with results picked by remote.
- Muted live preview of the selected channel in the Home header.
- Channel browser over the player: Similar, Recent, and every category.
- Continue Watching row. Hold OK to remove a channel (#2087).
- Guide health status, manual refresh and time offset (#2183).
- Buffer and stall details in playback stats (#2184).

## Improvements

- Smaller cards, sidebar icons and logo, with larger card text.
- Text and controls keep a 2.5% safe margin; backgrounds reach the edge.
- The focus glow is drawn outside the card, not over it.
- All new motion follows the reduced-motion setting.

## Bug Fixes

- Search results in the Guide can be selected with the remote.
- Back from a channel returns to the same card or search results.
- An offline channel shows a message instead of only its logo.
- Streams with several qualities no longer start stuck at a low one.
- Audio no longer continues after Back or Home.
- Dead channels stop retrying after a limit (#2089).
- Resuming the last channel times out instead of waiting forever (#2177).
- Phone landscape playback uses the full screen (#2088).

## Breaking Changes

No breaking changes.

## Known Limitations

- Resting on a channel in the full channel grid for 1.2 seconds opens it.
- Geo-blocked channels keep loading instead of explaining the block.
- No recording, cloud favorites sync or cloud playlists.

## Installation

Upload `Aika-Stream-0.0.4-32.aab` to Internal testing, then Production.
Uninstall a sideloaded copy before installing from Play.

## Legal Notice

This application is an IPTV player. It does not provide television channels,
media content, or playlists. Users are responsible for supplying legally
authorized IPTV playlists.
