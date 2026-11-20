# ADR-0029: Coins LLM Constrained-Extraction Seam over Mind Runtime

## Status

Accepted

## Date

2026-08-16

## Context

Airo Mind (Milestone 26) provides the on-device AI runtime for the super app:
- `LlmBackend` Rust core trait (`#1628`) with GBNF grammar sampling, token statistics, and memory unload.
- Intelligent model manager (`#1630`) handling integrity-verified, quota-enforced GGUF acquisition.
- Device-tier policy (`#1631`) computing hardware capabilities (RAM, storage, SoC, thermals).
- Evidence-grounded meeting intelligence pipeline (`#1632-#1636`).

Coins (Milestone 27) introduces on-device finance intelligence (natural language bill splitting `#1645`, receipt itemization `#1646`, natural language expense querying `#1647`, smart categorization `#1648`, and subscription anomaly detection `#1649`).

Spawning an independent LLM runtime or loading a second concurrent model in Coins would cause immediate out-of-memory crashes on mobile devices (ADR-0002 memory ceilings). Furthermore, unconstrained free-text generation in finance introduces fatal risks of hallucinated amounts, fabricated split shares, or prompt-injection data leaks.

## Decision

1. **Shared Runtime Consumption**: Coins never instantiates its own LLM engine or model manager. It consumes the existing Mind runtime through a typed extraction seam (`CoinsExtractionService`).

2. **Schema-Constrained Generation Only**:
   - Every single-turn extraction call requires a typed `ExtractionSchema<T>` pairing a formal JSON Schema with a compiled GBNF grammar (`grammarGbnf`).
   - The native sampler clamps tokens to the GBNF grammar rules so the model is structurally incapable of producing free text outside the schema.
   - Return type is strictly `ExtractionResult<T>` — either valid typed struct `T` or typed `ExtractionFailure`. Unparsed text is never exposed as a fallback result.

3. **Fixed Schema Registry**:
   - `billSplit`: Parses amounts, descriptions, and participant splits.
   - `receiptItemization`: Parses merchants, line items, and itemized splits.
   - `expenseQuery`: Parses semantic filters for on-device transaction search.

4. **Failure Taxonomy & Degradation**:
   - `ExtractionFailureKind.tierUnavailable`: Device tier too low (`none` or insufficient memory) or Pro entitlement absent.
   - `ExtractionFailureKind.modelNotResident`: Model not downloaded or unloaded due to system pressure.
   - `ExtractionFailureKind.schemaViolation`: Output failed strict grammar or JSON parser bounds.
   - `ExtractionFailureKind.timeout`: Inference exceeded latency budget.
   - `ExtractionFailureKind.cancelled`: Job was cancelled before completion.
   - Every feature caller MUST provide a rule-based/manual fallback path (e.g. `QuickAddExpenseParser`, regex categorizer, manual form) when extraction fails or is unavailable.

5. **Off-Main-Isolate Execution**:
   - All token parsing, JSON validation, and FFI dispatch must execute off the Flutter main isolate via `runOffMain()` / `core_workers`.

6. **Strict Security Isolation**:
   - The extraction service and domain schemas reside in `feature_coins_core`.
   - `feature_coins_core` strictly forbids dependencies on `platform_coin_vault` and any vault repository, verified by static AST tests (`vault_boundary_test.dart`). A prompt injection cannot read vault items if the service's dependency graph has no access to the vault.

7. **Web Compatibility**:
   - Pure Dart contract with platform-isolated implementations. No native `dart:ffi` dependency in core contracts; web release builds compile without errors.

## Consequences

- Zero runtime duplication between Mind and Coins.
- Guaranteed numeric and structural validity on extracted splits and receipts.
- Clear graceful degradation on entry-level hardware.
