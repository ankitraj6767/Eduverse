# ADR proposal: Provider payment events and duplicate handling

**Status: Proposed.** This is a design and acceptance gate, not an enabled
endpoint, provider protocol, deployment, or decision to collect money.

## Decision

Keep the current offline ledger unchanged. It records money already received
outside Eduverse under staff permissions, and an append-only reversal corrects
that internal record; it does not refund money. An issued invoice and the exact
staff/linked-family receipt reads retain their existing semantics. Do not map an
online event to an offline method such as `OTHER`, or use it to change current
receipts, balances, audit meanings or family visibility.

The signed internal slice proves invoice issuance, exact offline replay,
protection against two operations using the same remaining balance, and an
append-only reversal. It does not establish a provider payment, settlement,
accounting posting, reconciliation or a refund. See the
[fee API](../contracts/openapi/school-directory.yaml),
[recorded integrity contract](../contracts/openapi/invoice-recorded-integrity.yaml),
and [release gates](RELEASE_GATES.md).

## Future boundary and durable deduplication

- A supported provider adapter must authenticate bounded **raw request bytes**
  before interpreting the payload. Establish that provider's signature,
  canonical bytes, transport freshness, retry and rotation rules in its
  reviewed sandbox. Reject invalid, oversize or ambiguous input, including
  duplicate fields. An untrusted routing hint may select a single candidate
  key, but cannot establish authority by itself. A designated integration
  operator owns environment-specific keys, account binding, rotation and
  retirement in managed secrets. Never share keys across tenants or
  environments or expose them to clients. Do not persist or log raw payment
  credentials, card data, signatures or request bodies.
- The verified, configured connector account maps to one school. Resolve the
  event's reference against a pre-existing server-created attempt already
  bound to that exact account, school, issued invoice, currency and expected
  minor-unit amount for the declared movement. A payload's school or invoice
  fields, a client success screen and a matching amount alone confer no
  authority. Never look up a missing attempt outside its trusted account.
- Distinguish **rejected** input (not authenticated or not valid for the trusted
  scope) from a **verified, unapplied** observation. An unresolved binding,
  amount/currency mismatch or out-of-order event creates no application
  candidate; any future quarantined evidence must be minimal, scoped and
  separately governed. An authenticated, bound candidate is still unapplied.
  Only a later independently defined posting policy could create a financial
  effect. Do not treat acceptance, acknowledgement or an error as settlement.
- Use two independent, account- and environment-scoped uniqueness boundaries:
  the stable provider **event reference**, and the stable **funds-movement
  reference plus movement kind**. An exact logical repeat of an event returns
  the previous outcome. Same event reference with materially changed data is a
  conflict, not an update. Distinct events reporting the same exact movement
  cannot each create a financial effect; conflicting movement data is held,
  not overwritten. Do not deduplicate different legitimate partial captures
  or refunds by generic payment ID. The adapter must establish stable semantics;
  retry envelope timestamps/signatures are not event identities.
- Future durable intake and deduplication must use database constraints and
  one transaction, not a process cache or a check-then-insert race. Acknowledge
  according to the chosen provider's contract only after any promised durable
  state commits. Prove both concurrent delivery and loss of the response
  after commit. Do not automatically retry an ambiguous financial application;
  a provider retry must not create a second application.

## Decisions required before implementation

Choose and approve the sandbox provider and per-school merchant/account
ownership; define attempt creation/expiry, exact amount and currency, concurrent
attempts and checkout pause, including how authorized in-flight callbacks remain
visible without silently dropping or applying them. Agree which verified
external movements may change which balances or generate a receipt and at what
point, how offline and online records coexist, and the immutable double-entry
posting, corrections and accounting-period rules. Separately decide how to
match settlement statements, fees and exceptions; how refunds are requested,
approved and independently matched; and what evidence may be retained,
audited or investigated. A callback alone does not prove a bank settlement.

## Acceptance and stop line

A future dedicated synthetic rehearsal needs same-account positive and
two-school controls; wrong key, stale envelope, wrong account/invoice/currency/
amount and unknown-attempt negatives; equal repeats, changed-event conflict,
distinct events reporting the same movement, competing deliveries and crash/
retry. Independently prove the durable outcome and verify that all existing
offline invoices, receipts, reversals, linked reads and audits are unchanged.
Later provider sandbox, reconciliation and refund evidence remain separate.

**Worked synthetic example:** Fake account A has a prebound attempt for one
fictional issued invoice, 733 minor units in KWD (KWD 0.733).
Verified event E1 reports capture C1 for those exact values. An identical E1
retry and verified E2 reporting the same C1 produce one **unapplied** candidate.
E1 with `734`, or C1 presented for account B's invoice, cannot apply or change
that candidate. No receipt, ledger entry, payment, refund or notice is created.

Do not add a webhook route, authentication exception, fake provider success,
checkout, provider secret or production feature flag under this proposal.
Use no real payer data, keys, money, notifications or public ingress. Keep the
existing [synthetic staging boundary](../infra/staging/README.md) and
[deployment approval](DEPLOYMENT.md); meet the
[requirements and Scenario F](PRODUCT_REQUIREMENTS.md) in separately
reviewed phases rather than claiming this proposal or the signed offline
evidence completes them.
