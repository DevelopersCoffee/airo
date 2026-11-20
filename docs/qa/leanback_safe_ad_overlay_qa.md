# Leanback-Safe Ad and Dismiss Overlay QA Protocol & Audit Report

**Issue Reference**: #1623 (Leanback-safe ad/dismiss overlay guardrail)  
**Date**: November 2026  
**Audience**: TV Experience Architect, Chief UX Officer, Chief QA Officer  
**Applies to**: Airo TV (Android TV, Fire TV, Google TV, 10-foot Leanback profiles)  

---

## 1. Context & Purpose

Televisions (specifically older Fire TV Stick models, entry-level Android TV dongles, and HDMI displays operating under active manufacturer overscan) crop between 2% and 5% of the outer edges of the viewport. Content placed closer than **32 logical pixels horizontally** or **24 logical pixels vertically** (`TvOverscanConstants.padding`) can be completely truncated or pushed off-screen.

If ad banners, QR pairing dialogs, or pause overlays place their close or dismiss buttons in this unbuffered boundary without D-pad accessibility, the 10-foot user becomes permanently trapped in an unclosable overlay—an avoid-list failure condition in competitive IPTV research.

---

## 2. In-App Control Audit Results

| Overlay / Screen | Original Location | Defect Risk | Hardened Remediation | Verification |
|---|---|---|---|---|
| **TvPlaylistQrDialog** (Empty-state Onboarding) | Unbounded dialog inset padding | Truncation of 'Cancel' button on 540p viewports | Enforced `TvOverscanConstants.padding` dialog insets + `SingleChildScrollView` container | Verified on 540p, 720p, 1080p |
| **Playback Pause Ad Card** | Fixed center box without D-pad dismiss control | No D-pad reachable way to close ad/resume stream | Added `tv-pause-ad-dismiss-button` and `tv-pause-ad-resume-action` focusable controls | Tested D-pad autofocus & activation |
| **Context Menu Overlay** | Right padding 20px (under 32px overscan budget) | Action labels and Close button cropped by 12px on Fire TV | Expanded padding to `TvOverscanConstants.horizontalInset` (32px) and width to 320px | Verified within safe area |

---

## 3. Physical Device Verification Protocol (Fire TV / Android TV Rig)

### Test Setup
1. **Target Hardware**:
   - Amazon Fire TV Stick Lite / 4K Max (1st & 2nd Gen)
   - Chromecast with Google TV (4K & HD)
   - Physical reference TV with Overscan enabled ("16:9" mode instead of "Screen Fit" / "Just Scan")
2. **Steps**:
   - Boot Airo TV into empty state with no saved sources.
   - Observe `TvPlaylistQrDialog`: Ensure the full QR code, headline text, and "Cancel" button have $\ge 32\text{px}$ clear margin from the bezel. Click D-pad Center to cancel.
   - Start playback of a live channel, press D-pad Pause.
   - Verify pause ad card renders with the focus on "Resume Playback" / Dismiss icon.
   - Press D-pad Center: playback immediately resumes and overlay disappears.
   - Open context menu (Menu key or long-press Center): confirm every icon, label, and "Close" action has ample right-side margin and remains fully legible.

---

## 4. Automated Regression Verification

The overscan safety invariants are continuously enforced in CI by:
- `packages/core_ui/test/widgets/tv_overscan_safe_area_test.dart`
- `packages/feature_iptv/test/iptv/presentation/tv/leanback_safe_ad_dismiss_overlay_test.dart`
