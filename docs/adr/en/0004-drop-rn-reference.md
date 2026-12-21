# ADR-0004: React Native is no longer the behaviour reference

*English translation of [`../0004-drop-rn-reference.md`](../0004-drop-rn-reference.md). The Vietnamese file is authoritative.*

- **Status:** Accepted. Decided by the owner on 17 Nov 2026, confirmed in chat on 28 Nov 2026;
  recorded as an ADR on 29 Nov 2026 (Master Audit D-02).
- **Partly supersedes** [ADR-0001](0001-native-ios-platform-strategy.md), as listed below.

## Context

ADR-0001 (5 Oct) placed the native iOS app in `apps/ios/`, kept `native/` (React Native) as the
Android app, and locked shared logic with golden vectors run in both TS and Swift. Until mid-
November all native work "ported real behaviour from RN" and compared screens in
`design/*/RN-PARITY.md`. On 17 Nov the owner dropped RN; the repository documents only caught up
on 28–29 Nov.

## Decision

1. **The React Native app in `native/` is no longer the behaviour reference.** New features follow
   `apps/ios/docs/PRODUCT_DECISION_V1.md` and the owner's decisions. No more porting or RN
   comparison; no new `RN-PARITY.md`.
2. **The `native/` folder stays in the repository** — not deleted.
3. **`native/tools/check.mjs` remains a CI gate** (`gate`), and existing goldens generated from RN
   code keep running as regression tests. No new goldens are generated from RN code.

## Parts of ADR-0001 that no longer apply

| ADR-0001 | Now |
|---|---|
| Decision 2: "`native/` … remains the Android app" | There is no Android app from RN; `native/` keeps only the checker and history. |
| Decision 3, second half: shared logic "locked by golden vectors run in both TS and Swift" | Existing goldens still run (regression); new logic is locked by Swift tests in `ASCNDCore`, no TS copy needed. |
| Decision 3, middle: "iOS does not recompute numbers the server computed" | No longer true in some places (e.g. readiness is computed in the app — Master Audit SEC-05 / AUD-20). Recorded as fact; fix or accept is audit item P0-03, pending the owner. |

All other ADR-0001 decisions (SwiftUI, XcodeGen, ASCNDKit, minimum iOS, shared backend, no
`apps/web`, root legacy not yet cleaned) stand.

## Consequences

- `PARITY_MATRIX.md`, `PORTING_INVENTORY.md` and `design/*/RN-PARITY.md` are history, not to-do lists.
  **20 Dec 2026:** the owner had them removed from the tree, together with `NATIVE_IMPROVEMENTS.md`
  (still in git history); `native/tools/check.mjs` and the existing goldens remain the CI gate.
