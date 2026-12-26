# Standard Marketplace scenario v1

Small reusable synthetic dataset, following six logical roles from the other
standard scenarios. Each run creates fresh PostgreSQL identities and uses their
IDs for the isolated Redis notification channels. No money or provider call.

- Six products: four published, one draft, one archived; category/location
  filters, equal-price cursor tie, exact per-role visibility, both block
  directions, image metadata and original synthetic PNG bytes via local storage.
- Cart quantity boundaries, unavailable/private/own products, mixed currency
  checkout rejection with cart/stock preserved, last-stock checkout denial.
- Two orders, one received and one cancelled. Real API checkout and replay,
  exact stock conservation and role-based transitions. Checkout retains cart
  under the current contract; explicitly delete ordered lines as the client
  does, then check a repeated reorder adds only currently available items.
- Exact order price/title snapshots despite later product edits, history
  actor and tracking code, role-specific lists with one-item pagination.
  Reapply migrations and replay checkout through a new service/pool; verify
  unchanged ID/status/amount/stock and no new notifications.
- Review before/after receipt, rating validation, one review and edit,
  reviewer block masking while preserving sold count. Notification center
  recipient, read replay, Redis invalidation counts; scoped durable row counts.

Run from backend using explicitly disposable PostgreSQL and Redis:
`go test ./cmd/feed -run '^TestStandardMarketScenarioIntegration$' -count=1 -v`.
All product/cart/order/review/notification mutations are actual HTTP handlers;
SQL arranges synthetic accounts, sessions and block relations and verifies
persisted counts. Cleanup only deletes the fixture seller's orders and users.
No Redis flush, live payment/provider, frontend UI or migration modifications.
