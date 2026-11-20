# ADR 0028: Coins Nearby Sync Offline Ledger Merge Policy

## Status
Accepted (Council: Chief Architect, Chief Security Officer)

## Context
Coins establishes a three-tier participation model in ADR 0027:
1. Local (default, no account, zero egress, text share)
2. Nearby Sync (offline device-to-device merge over LAN, no account)
3. Airo Cloud (opt-in, account required, live sync)

Nearby Sync provides peer-to-peer two-way ledger synchronization for users in physical proximity (e.g., roommates, travel companions, dinner splitters) on the same local Wi-Fi without creating an account or sending financial data to any external server.

Because multiple devices may independently log or edit expenses offline, merging two ledgers over an ad-hoc local connection introduces the risk of data loss, duplicate expenses, or silent reconciliation errors. In financial applications, **money must never be silently reconciled** — losing or duplicating an expense is fundamentally worse than asking the user for confirmation.

## Decision

### 1. Transport & Discovery
- **Local Network Only**: Transport uses short-lived, ephemeral HTTP-over-LAN endpoints (`AiroLanSyncService` pattern).
- **Zero Internet Egress**: Both server and client reject any remote or non-RFC 1918 private IP addresses. Sockets cannot connect to external internet hosts.
- **Pairing & Human Confirmation**: Transfers are guarded by a human-confirmed 6-digit pairing code shown on the sender device and typed on the receiver device.
- **Encryption in Flight**: Payloads are symmetrically encrypted (AES/HMAC with PBKDF2 key derivation using the pairing code and a cryptographically random salt/nonce). Plaintext ledger data is never transmitted on the wire.
- **Ephemeral Lifecycle**: The listening HTTP endpoint is torn down immediately upon transfer completion or when the 3-minute TTL expires, whichever comes first.

### 2. Conflict & Merge Rules
1. **Expenses Immutability & Appends**:
   - Expenses with distinct IDs created on either device are merged via union (append-only).
   - If an expense ID exists on both devices with identical attributes, it is retained as a single deduplicated entry.
2. **Concurrent Edit Conflicts**:
   - If an expense ID exists on both devices with differing amounts, splits, or payers:
     - The merge engine **flags an explicit conflict** (`AiroExpenseConflict`) rather than silently applying last-write-wins.
     - Conflicting expenses are staged for user review; the original local state is preserved until the user chooses an option (Keep Mine, Accept Incoming, or Split the Difference).
   - Non-financial metadata updates (notes, description) where amounts and splits match resolve by `updatedAt` timestamp (last-write-wins).
3. **Deletions**:
   - Deletions are represented by soft-delete tombstones (`isDeleted = true`, `updatedAt`).
   - A deletion overrides an earlier edit only if `deletedAt > updatedAt`. If an edit occurred after the deletion timestamp on another device, it is flagged as a conflict for user confirmation.
4. **Member Reconciliations**:
   - Member lists are merged by member `userId` / name union.
   - Conflicting currency codes or roles default to creator assignment or prompt for resolution.

### 3. Partial & Interrupted Transfer Resilience
- **Two-Phase Atomic Commit**:
  - Receiver streams the encrypted payload into an in-memory staging buffer.
  - Payload integrity (SHA-256 checksum and decryption authentication tag) is verified before any database or repository mutations occur.
  - If network drops, socket times out, or transfer is interrupted mid-payload, the staged buffer is discarded completely. Neither device is left in a partial, inconsistent, or corrupted state.

### 4. Privacy Invariant Preservation (#1651)
- The unconditional AI claim ("The AI never sees your money leave your phone") is strengthened: Nearby Sync is purely a deterministic data transfer and ledger merge mechanism with no AI inference and zero cloud egress.

## Consequences
- **Positive**: True zero-account offline multi-device synchronization; 100% deterministic merge semantics without risk of phantom debts or lost payments.
- **Negative**: Concurrent edits to the same expense require user interaction to resolve rather than auto-resolving.
