# Community Launch Playbook: Rules, Sequence, and Prohibited Tactics

This document governs external developer and product communications across Reddit, forums, and technical communities.

---

## 1. Per-Community Rules & Guardrails

| Community | Rule / Policy | Consequence of Violation | Strategy / Posting Posture |
|---|---|---|---|
| **r/AndroidTV** | **Rule 8**: Strict 10:1 participation ratio before self-promotion. | Immediate post removal by moderators. | Actively participate in technical discussions for weeks prior. Never post a generic product launch. |
| **r/androidapps** | All showcases and app launches moved to **r/droidappshowcase**. | Immediate post removal. | Never post "check out my app" in r/androidapps. Use r/droidappshowcase or answer relevant help queries. |
| **r/LocalLLaMA** | Engineering depth and measured benchmarks over product pitches. | Downvoted, labeled spam, or buried. | Publish real technical case studies (e.g. cross-compiling llama.cpp/whisper.cpp via Flutter FFI, NDK bugs, Metal acceleration) with reproducible code. |
| **r/IPTV_Help_Desk** | Technical troubleshooting and support community, not a marketing venue. | Flagged as off-topic spam. | Only participate when offering genuine technical assistance or architectural clarity. Note that `r/IPTV` is banned/private. |
| **r/ynab** | Competitive alternative discussions only welcome from authentic users. | Hostile backlash if perceived as shilling. | Focus on open-source format compatibility (CSV/YNAB migration) and offline privacy. Do not promote unsolicited links. |

---

## 2. Launch Sequence & Execution Ladder

1. **Verify Participation Ratio First**:
   - Ensure the account has at least 10 high-value, non-promotional comments in the target community over preceding weeks.
2. **Lead with Engineering Specifics, Not Bullet Lists**:
   - The community actively rejects "vibe-coded" marketing.
   - Lead with concrete implementation facts: off-isolate Rust byte scanning (`airo_core`), watchdog timers, frame-drop prevention, zero memory allocations in audio callbacks.
3. **State Content Boundaries Explicitly**:
   - State clearly upfront: **BYO playlist only, zero bundled streams or playlists, no content hosting or scraping**.
   - Emphasize local-first offline execution.
4. **Disclose the Free / Paid Boundary Transparently**:
   - State exactly what is free (Favorites, Search, Guide browse, EPG time grid) and what belongs to Pro/Scale (MultiView, multi-provider sync). Hiding this destroys user trust.
5. **Link the Public Open-Source Repository**:
   - Provide direct links to GitHub code files and ADRs. Open source is the ultimate defense against abandonment fears and low-effort accusations.
6. **Engage with Every Reply**:
   - Respond with technical precision, reproducibility steps, and humble transparency—especially to skeptical or hostile comments.

---

## 3. Prohibited Tactics (Zero Tolerance)

- ❌ **No Sockpuppets or Astroturfing**: No fake accounts, manufactured engagement, vote manipulation, or undisclosed internal team comments.
- ❌ **No Misleading Open-Source Claims**: Accurately explain the open-core boundary (`packages/airo_pro_bootstrap` seam) and never claim proprietary extensions are FOSS.
- ❌ **No Estimated / Unverified Benchmarks**: Only publish measured metrics captured from physical test rigs with full hardware specs.
- ❌ **No Piracy or Bundled Content Association**: Never name, link, or discuss unauthorized playlist feeds or piracy providers.

---

## 4. Community Tracking & Audit Log Template

Before any launch post or showcase is scheduled, complete this audit:

```markdown
### Community Post Preflight
- **Target Subreddit**: [e.g. r/AndroidTV]
- **Poster Account**: [Username]
- **Current Community Ratio**: [X non-promotional comments : Y promotional posts] (Must be >= 10:1)
- **Content Boundary Stated**: [Yes / No]
- **Free/Paid Boundary Disclosed**: [Yes / No]
- **Technical Evidence Linked**: [Commit / PR / Doc Link]
- **Reviewed Against Prohibited List**: [Approved by Date/Author]

### Post Outcome Record
- **Date Posted**: [YYYY-MM-DD]
- **Direct URL**: [Link]
- **Outcome**: [Score, Comments, Mod actions, Sentiments, Feedback]
```
