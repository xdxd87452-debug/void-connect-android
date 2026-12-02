# THE VOID CONNECT — Gate 1 Android Foundation

Standalone Flutter MVP prototype with deterministic mock repositories. **DEMO / PROTOTYPE ONLY.** No real payments, no backend, no production credentials, no authorization.

Reference repository (untouched): `C:\Users\cloud\Downloads\Android App` (`xdxd87452-debug/the-void-connect-prototype`, commit `fb90f1d`).

---

## 1. Project

- Directory: `C:\Users\cloud\Downloads\void-connect-android`
- Package: `void_connect`
- Platform generated: Android only (`flutter create --platforms android`)
- Flutter: 3.47.4 stable · Dart 3.13.3 · Gradle 9.3.1 · AGP 9.1.0 · JDK 17 (compile options) / Android Studio JBR 21 (toolchain)
- Reference repository status: `git status` clean at `fb90f1d`; no file in the reference tree was modified.

### Dependencies

| Dependency | Reason |
|---|---|
| `flutter` (SDK) | Material 3 Android-first UI. |
| `cupertino_icons` (SDK template) | Template icon set; no extra runtime dependency. |
| `flutter_test` (dev) | Unit, domain and widget tests. |
| `integration_test` (dev) | Device-dependent critical journeys. |
| `flutter_lints` (dev) | Static analysis baseline. |

No state-management, networking, database or payment packages were added. State management uses Flutter's `ChangeNotifier`: one `AppController` is created at the root and injected into every screen. This is sufficient for a deterministic in-memory prototype and avoids implying a persistence layer exists.

### Structure

```text
lib/
  app/                 app root, role-aware shell, dark Material 3 theme
  domain/              pure Dart: entities, enums, money, commission, refund engine,
                       accounting, entitlement, lifecycle state machine, validation
  repositories/
    interfaces/        abstract AppRepository (server-authoritative intents)
    mock/              deterministic mock implementation + seed state
  state/
    controllers/       AppController (ChangeNotifier)
    view_models/       Admin/Partner metrics and selectors
  services/
    demo/              demo boundary labels
    security/          trust-boundary constants
    logging/           redacted logger (no PAN/CVV/tokens/secrets)
  ui/
    screens/member/    Home, Explore, Business detail, Cart/Checkout, Membership,
                       Onboarding, Activity, Profile
    screens/partner/   Dashboard, Verify, Quick Charge, Transactions
    screens/admin/     Overview, Financials, Commissions (lightweight demo inspection)
    widgets/           DemoNotice, StatusChip, MoneyText, MetricCard, SectionCard,
                       EmptyState, InfoRow
test/
  domain/financial/    ported 13 calculator tests
  domain/lifecycle/    ported 20 state/lifecycle tests
  domain/              additional domain/security tests
  widget_test.dart     widget tests
integration_test/      device-dependent journeys
android/               manifest + backup/data-extraction rule resources
```

### Architectural decisions

1. **Domain is pure Dart** — no Flutter imports. All money is `BigInt` internally and decimal integer `String` at boundaries; no `double` and no unsafe integer coercion.
2. **Repository interface expresses intents**, not outcomes: callers supply `catalogItemId`, `quantity`, `idempotencyKey`, `redemptionReference` and request mode; they never supply a price, commission, settlement status or journal posting.
3. **Mock repositories are in-memory and non-authoritative.** Future Supabase/RPC implementations replace `MockAppRepository` without changing screens or domain rules.
4. **Statuses are explicit state machines.** Invalid order/invoice/allocation transitions are rejected.
5. **Journals are complete validated transactions.** `buildBalancedJournal` rejects unbalanced postings; no API exposes arbitrary debit/credit posting.
6. **Configuration is separated:** country, currency, locale, timezone, tax policy, payment provider, payment method and commission policy are independent fields. VND (`₫`, 0 fraction digits) is the only enabled currency; USD with 2 fraction digits exists for precision tests only.

---

## 2. Financial parity — 33 reference tests ported

Source: `tests/calculator.test.js` (13) and `tests/state.test.js` (20). Every reference test name maps to one Dart test. All pass.

### Calculator (13/13) — `test/domain/financial/calculator_test.dart`

| # | Reference test | Dart test | Result |
|---|---|---|---|
| 1 | `100000 at 10% → 10000 commission / 90000 merchant` | same name | pass |
| 2 | `33333 at 10% → 3333 commission / 30000 merchant` | same name | pass |
| 3 | `99999 at 10% → 9999 commission / 90000 merchant` | same name | pass |
| 4 | `125500 at 10% → 12550 commission / 112950 merchant` | same name | pass |
| 5 | `values above Number.MAX_SAFE_INTEGER stay exact BigInt strings` | same name | pass |
| 6 | `rate precedence: partner override > category rate > global default` | same name | pass |
| 7 | `mixed-category cart aggregates per-line floored commissions` | same name | pass |
| 8 | `quickChargeEligible gates Quick Charge perks; product offers never leak` | same name | pass |
| 9 | `Quick Charge uses resolved rate and optional eligible discount` | same name | pass |
| 10 | `multi-step partial refunds track cash and per-line base, absorbing final rounding remainder` | same name | pass |
| 11 | `refund validation rejects invalid cash and per-line base amounts` | same name | pass |
| 12 | `refunds can target different assessment lines independently` | same name | pass |
| 13 | `idempotency keys are unique per intent` | same name | pass |

Intentional difference: the JS test uses `assert.throws(...)` regexes; Dart uses typed matchers (`RangeError` / message predicates) with the same phrases.

### State/lifecycle (20/20) — `test/domain/lifecycle/state_test.dart`

| # | Reference test | Dart test | Result |
|---|---|---|---|
| 1 | `expired membership with active card/QR grants no benefits` | same name | pass |
| 2 | `membership validity dates are enforced even when status says ACTIVE` | same name | pass |
| 3 | `POS entitlement additionally requires active card and QR token` | same name | pass |
| 4 | `commission rates are integers between 0 and 10000 bps` | same name | pass |
| 5 | `allocation can only be SETTLED at exactly the expected amount` | same name | pass |
| 6 | `invoices accept uninvoiced Mode 2 assessments with remaining commission` | same name | pass |
| 7 | `invoice payment posts one balanced simulated journal` | same name | pass |
| 8 | `A. partial refund before invoice bills only the remaining Mode 2 commission` | same name | pass |
| 9 | `B. refund after invoice issue creates an adjustment and reduces amount due` | same name | pass |
| 10 | `C. refund after invoice payment creates a merchant credit note and balanced journal` | same name | pass |
| 11 | `Mode 2 customer refunds post no Void customer-cash clearing movement` | same name | pass |
| 12 | `one Mode 2 commission reversal produces exactly one revenue-reversal entry` | same name | pass |
| 13 | `Mode 2 refund reduces the commission receivable before invoice payment` | same name | pass |
| 14 | `paid-invoice refund creates one merchant credit liability and reconciles journals` | same name | pass |
| 15 | `partially reversed uninvoiced commission remains in Admin accrued reporting` | same name | pass |
| 16 | `adjusted invoices remain visible in Partner invoiced reporting` | same name | pass |
| 17 | `merchant credits cannot offset another business invoice` | same name | pass |
| 18 | `multi-line partial refund reconciles cash and commissionable base per line` | same name | pass |
| 19 | `retry reuses the frozen draft quote and validates business/member` | same name | pass |
| 20 | `admin receivables are Mode 2 only; Mode 1 exceptions stay in split metrics` | same name | pass |

No test could not be ported. No invented test replaces a parity test.

### Additional domain tests (15) — `test/domain/additional_test.dart`

Currency precision and unsupported currency rejection; mixed-currency cart/payment rejection; commission precedence and snapshot immutability; 12% partner override; provider fee bearer default; Mode 1 capture vs routing vs settlement; independent merchant/Void allocations; partial then final refund; over-refund rejection; invoice adjustment vs post-payment credit note; business/currency credit isolation; journal balancing; duplicate operations; invalid transitions; Jordan expired membership and duplicate redemption rejection.

### Widget tests (9) — `test/widget_test.dart`

Five-tab navigation and persistent demo notice; Jordan expired-perk rejection; Explore filtering; Explore empty state; cart/checkout simulated receipt; partner workspace and business switching; Mode 1 and Mode 2 Quick Charge notices; admin inspection metrics; role-switcher boundary labeling.

### Integration tests (3) — `integration_test/app_test.dart`

Member cart checkout receipt; partner Quick Charge both modes; admin inspection metrics. Execution status is reported separately from unit/widget results.

---

## 3. Implemented functionality

- **Member:** five-tab Android navigation, approved-partner directory with search/category filters, business profiles, catalog, cart, checkout with Mode 1/2 selector, membership card with demo QR lifecycle, Jordan Lee expired-membership scenario, activity/receipts, demo persona switching, onboarding.
- **Partner:** role-gated workspace, approved-business switcher, member/QR verification with independent reasons, normal non-perk sale path, Quick Charge, mode selector, snapshotted commission breakdown, fee bearer, failure simulation, transaction history.
- **Admin (demo inspection):** separated receivables/credit/reversal metrics, reconciliation queue, refund history, balanced journal inspection, invoice issuance/adjustment/payment, merchant credit notes.
- **Domain/repository:** exact BigInt financial engine, commission precedence and snapshots, Mode 1 independent allocations, Mode 2 accrual/invoice/credit lifecycle, refunds, metrics, explicit state machines.

### Demo boundaries displayed in-app

`DEMO / PROTOTYPE ONLY`; simulated transactions do not move real money; role switching is not authorization; QR tokens are not live credentials; journals are `SIMULATED_DEMO_ONLY`; entitlement decisions are local mock evaluations and offline redemption is unsupported.

---

## 4. Security assessment (Gate 1)

| Area | Status |
|---|---|
| No PAN/CVV/CVC fields or logs | **Implemented** — models contain no cardholder-data fields; redacted logger rejects long digit strings. |
| Client cannot create authoritative settlement | **Implemented at interface level** — repository intents contain no outcome fields; mock still simulates settlement locally. |
| Actor identity not client-authoritative | **Designed for a later gate** — future RPC must derive `auth.uid()`; Gate 1 demo `memberId` is a navigation selector only. |
| Cleartext traffic disabled | **Implemented and verified in merged manifest.** |
| `allowBackup=false`, legacy rules, Android 12+ extraction rules | **Implemented and verified in merged manifest and XML resources.** |
| MFA, JWT `aal`/`amr`, RLS, SECURITY DEFINER hardening, webhooks, audit outbox, recovery, QR replay resistance, throttling | **Designed for a later gate** — not implemented. |
| Role switcher as authorization | **Not implemented by design** — explicitly labeled demo navigation. |
| Production secrets | **Not present** — none committed, none required by the mock. |

---

## 5. Gate 2 preparation (not implemented)

Supabase Auth, verified TOTP MFA, JWT validation, session revocation, RLS/grants, tenant isolation, atomic RPCs, actor derivation, worker identity, locked financial transactions, immutable snapshots, balanced journal RPCs, webhook inbox with signature verification/idempotency/ordering/dead-letter, durable audit outbox, dual control, account recovery, QR replay resistance, brute-force/session controls, redacted logging and secret scanning. Payment-provider gate additionally requires jurisdiction, licensing, PSP scope, PCI DSS scope, settlement feeds and independent reviews. None of these are claimed as present in Gate 1.

---

## 6. Known limitations

- Mock repositories are in-memory and provide no database atomicity, row locks, concurrency control or RLS.
- Android backup exclusions are configured and inspected, but no restore attack simulation was performed.
- Real-device smoke testing depends on emulator/device availability; see final report for execution status.
- Visually, the prototype prioritizes coherent product structure over production polish; no backend-driven states exist.
- Only VND is enabled; no FX, multi-country routing or tax engine.
- Admin screens are lightweight demo inspection, not the production portal.

---

## 7. Gate 1 remediation (AUDIT-01 through AUDIT-09)

- **AUDIT-01 / AUDIT-08:** User-facing intents are now `CatalogCheckoutIntent` (catalog item IDs + quantities + optional offer ID) and `MerchantAttestedSaleIntent` (merchant-attested amount + reference). Prices, commission snapshots, fee bearers, currency, settlement amounts and statuses are resolved authoritatively by the repository/domain. Client-supplied actor/business context remains a visibly non-authoritative demo selector.
- **Request fingerprinting:** The idempotency namespace is exactly `(businessId, operation, idempotencyKey)`. A canonical fingerprint covers the caller payload actually modeled here — member ID where supplied (including the token-derived member on redemption), normalized intent lines/amount/reference, offer ID and currency assertion. Same key + same payload returns the original outcome; same key + different payload throws `IDEMPOTENCY_CONFLICT`. Different businesses and different operations have separate namespaces; a different member under the same namespace is a fingerprint conflict, not an independent record. Individual operator identity is not modeled in Gate 1 and is therefore not covered by the fingerprint; Gate 2 must derive it from authenticated identity (`auth.uid()`) and the business-operator authorization model.
- **Fee policy:** `PARTNER_FEE_POLICY > GLOBAL_FEE_POLICY > UNSPECIFIED`, snapshotted on the payment. Fee amount remains informational (`0` in Gate 1), never proof of provider settlement.
- **AUDIT-03 / AUDIT-06:** Fresh Mode 1 transactions follow `CAPTURE (SUCCEEDED, allocations PENDING, assessment ACCRUED) → ROUTING ACK (PROCESSING / RECONCILIATION_REQUIRED, no journal) → VOID SETTLEMENT (exact amount, assessment PAID, balanced journal)`. Merchant settlement is independent. Provider-event, system-settlement and `DEMO / PROTOTYPE ONLY` simulator interfaces are separate. Seed `VC-000243` remains the historical settled scenario. This intentionally deviates from the legacy HTML/Vite behavior, which settled the Void allocation at capture.
- **AUDIT-04:** Admin metrics aggregate by `(businessId, currencyCode)` and expose `grossReceivablesMinor`, `openMerchantCreditsMinor`, `netReceivableExposureMinor` and `residualCreditLiabilityMinor`. Excess credit is shown as liability, not clamped away.
- **AUDIT-05:** Restored substantive assertions for expired membership verification, entitlement before/after card revocation, and direct invoiceability decisions via public domain selectors. All 33 reference test identities remain present.
- **AUDIT-02:** `RedactedLogger` is an allowlisted structured logger: enumerated events, constrained metadata keys/values, no free-form messages, no raw exception text, no PII/token fields.
- **AUDIT-07:** `verifyQrToken(tokenId, operatorBusinessId)` requires an active approved partner business context, identifies the member without redeeming, and distinguishes valid/expired/revoked tokens. `redeemBenefit` re-verifies token and entitlement atomically and rejects duplicate references.
- **AUDIT-09:** Release builds no longer fall back to debug signing. Missing `android/key.properties` fails with `Release signing configuration is missing`. Keystores and `key.properties` are Git-ignored. Debug builds remain unchanged.
- Tests after remediation: **69/69** (13 calculator parity, 20 lifecycle parity, 15 additional domain, 12 remediation/security, 9 widget). Integration tests are committed but not device-executed.

---

## 8. Commands

```bash
flutter analyze
dart format --output=none --set-exit-if-changed .
flutter test
flutter build apk --debug
flutter build apk --release   # expected to fail without release signing
flutter test integration_test/app_test.dart -d <device-id>
```
