# ADR 0027: Coins Guest Participation and Local Group Privacy

## Status
Accepted

## Context
Market research on personal finance and bill-splitting applications reveals that the primary point of churn for multi-party group splitters is forced registration and app installation for secondary participants ("guests"). Splitwise alternatives such as Splid, spliit.app, and paymeback.lol gain adoption primarily because they require zero account creation to participate in a shared bill.

Airo Coins is positioned as a private, local-first finance super-app ("The AI never sees your money leave your phone", #1651). Requiring an Airo account, cloud sync, or third-party server to settle a dinner bill contradicts both user expectations for frictionless splitting and Airo's privacy-first posture.

## Decisions

### 1. Three-Tier Participation Model
Airo Coins supports three distinct, mutually compatible participation modes:
1. **Local Mode (Default, Zero Egress)**:
   - Group members are local guest records typed by the group owner (Splid model).
   - All shared expenses and balance simplifications remain strictly on the creator's device.
   - Settle-up requests and breakdown summaries are shared as readable plain-text messages via the OS share sheet (SMS, WhatsApp, Signal, email).
   - Receivers require **no app installation, no account, and no network access to Airo infrastructure**.
2. **Nearby Sync (#1757, Local Network)**:
   - Direct device-to-device encrypted synchronization over local Wi-Fi/LAN via `airo_lan_sync_service`.
   - Token-protected, zero cloud egress, no account required.
3. **Airo Cloud (Explicit Opt-In)**:
   - Scoped strictly to shared group expenses when members explicitly opt into live cloud syncing.
   - Requires Google identity authentication.
   - Generates HTTPS invite links (`https://airo.app/coins/join?...`).

### 2. Privacy Claim Separation (#1651 Invariant)
The privacy positioning is split into two non-conflated claims:
- **AI Inference (Unconditional & Absolute)**: Every AI inference path (transaction extraction, auto-categorization, search, insights, bank alert parsing) runs 100% on-device with zero network egress in all modes.
- **Storage & Sync (Default-Local with Explicit Opt-In)**: Personal ledgers, bank transactions, and budgets never leave the device. Group expenses sync only if the user explicitly switches that specific group to Cloud Sync.

### 3. User Interface Requirements
- **Continuous Mode Visibility**: Every group screen prominently displays whether the group is operating in **Local Mode** or **Cloud Synced**.
- **No Dead Ends**: Choosing not to enable cloud sync must never block group creation, member additions, expense logging, debt computation, or settlement sharing. Local sharing is the primary action.
- **Reversibility**: Cloud sync can be switched back to local mode at any time, leaving existing historical data intact and halting future cloud egress.

## Consequences
- **Positive**: Complete offline capability, zero cloud operational cost for local groups, 100% privacy compliance with zero data leakage.
- **Negative**: In Local Mode, other members cannot edit expenses directly without their own sync link or nearby sync session.
