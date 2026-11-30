# PAY-REFUND-PARTIAL-IDEMPOTENCY — Multiple partial refund regression

**Governing decisions:** Accepted ADR-PAY-0010 (operation-specific idempotency) and ADR-PAY-0013 (Refund identity, multiple refunds, partial refunds and no-over-refund invariant).

## Scope

The Payments sandbox API regression exercises one captured synthetic payment with three distinct partial Refunds. Each successful logical refund has its own `refund_id`; retrying the first command with the same Idempotency-Key returns the same Refund, while reusing that key for a different amount is refused. A separate key creates a separate partial Refund.

The test also verifies that an over-refund against the remaining captured balance is refused without adding a refund event, and that the cumulative successful refund amount cannot exceed the original captured amount.

## Evidence boundary

This is a deterministic component/sandbox regression only. It does not establish durable PostgreSQL Refund persistence, concurrent native refund reservation, provider execution, settlement, webhook reconciliation, ERP posting, or protected/live money movement. The existing protected-runtime execution gate remains unchanged.

The regression is in `tests/payments.rs`:
`multiple_partial_refunds_have_distinct_identity_and_per_request_idempotency`.
