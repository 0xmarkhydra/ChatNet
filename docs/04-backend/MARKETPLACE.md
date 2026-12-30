---
document_id: BE-MKT-001
title: Marketplace Orders and Cart
version: 1.1.0
status: Draft
owner: Commerce Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Marketplace Orders and Cart

## Summary

The server creates order requests. A stored request does not establish payment or stock reservation.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/feed/marketplace.go:67](../../backend/cmd/feed/marketplace.go#L67).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Product and order | Separate IDs | Buyer or seller view | Reconcile from server | before and limit in marketPage |

### Proposed changes

Reconcile an ambiguous checkout before retrying. Keep the original key for the same operation. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Status

Marketplace is a subdomain implemented inside the Feed service. The committed source contains a backend foundation for product drafts, publishing, listing, cart management and pending-payment order requests.

It is **not** a complete production marketplace. Payment collection, seller fulfillment, shipment, refund, dispute and AI-first listing workflows are not established by this source baseline.

## 2. Data model

The base schema defines:
- market_products: seller, title, description, price amount/unit, stock and listing status;
- market_cart_items: buyer/product/quantity;
- market_orders: buyer, seller, idempotency key, total, price unit and payment-configuration status;
- market_order_items: order and product references with title/price/quantity snapshots.

The market_orders status constraint in the current schema is awaiting_payment_configuration. This is a deliberate guard, not a synonym for paid or accepted.

## 3. HTTP operations

All routes below are registered by [mountMarketplace](../../backend/cmd/feed/marketplace.go) and use `authx.Middleware` for bearer JWT verification, not `CachedSessionMiddleware` for active-session state. This is a source boundary, not an endorsement. See the [Auth caveat](AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle).

| Method | Path | Behavior |
|---|---|---|
| GET | /api/marketplace/products | List published products |
| GET | /api/marketplace/products/mine | List seller-owned products |
| POST | /api/marketplace/products | Create product draft |
| POST | /api/marketplace/products/{id}/publish | Publish an owned draft |
| GET | /api/marketplace/cart | Read buyer cart |
| PUT | /api/marketplace/cart/{id} | Add/update cart quantity |
| DELETE | /api/marketplace/cart/{id} | Remove cart item |
| POST | /api/marketplace/orders | Create or retrieve idempotent order request |
| GET | /api/marketplace/orders | List buyer order requests |

### Cart read pagination

A cart read without pagination parameters retains the legacy response shape (items only, up to 200). For paginated reads, request **limit** (1–200; default 200) and pass the returned **nextCursor** as the **cursor** query parameter for the next page. A null nextCursor marks the final page, including an empty cart. Invalid limits or cursors return HTTP 400. Ordering is descending cart update time and then descending product ID; clients must treat the cursor as opaque. Each page reads current data rather than a transaction-wide snapshot: reload the cart after a mutation or concurrent change. For consistent multi-page reads, request **versioned=1** with every page. The server adds an opaque **cartVersion** (including for empty carts), computed from the visible cart membership, ordering, quantities and product quote fields in the same database snapshot as that page. Clients must discard the entire accumulated result and restart from the first page if the version changes, with bounded retries. Seller profile details and refreshed media URLs are not versioned. Legacy requests without versioned=1 retain their prior response shape and query path. A versioned response is not a checkout quote, and the checkout operation is unchanged.

## 4. Transaction and validation behavior

The source validates product identifiers, pagination bounds, body size and JSON fields. Cart updates require a published product, a different seller from the buyer and sufficient stock for the requested quantity. Checkout uses a transaction and a buyer-scoped idempotency key to avoid duplicate order creation. The lookup uses buyer and key, not a fingerprint of the cart or seller. Reuse the key only for a retry of the same operation. Use a new key for a different checkout. Order items snapshot product title, price and quantity.

These implementation details do not establish stock reservation or a completed commercial checkout.

## 5. Payment and order-state boundary

Current checkout returns status awaiting_payment_configuration. The implementation does not:
- collect or reconcile real money;
- deduct Coin or Point;
- mark an order paid;
- reserve or decrement inventory as a completed sale;
- send a seller fulfillment notification;
- create shipment or refund records;
- settle seller revenue.

Do not infer a payment method from price_unit. It is a product price unit field, not proof of an approved financial instrument.

## 6. AI-first seller workflow

The historical AI-first marketplace specification describes a chat-driven seller assistant, AI-generated draft suggestions, seller confirmation, tool allowlists, media attachment and listing edits. This is a product proposal. The source baseline does not establish that AI can create/publish products through the proposed tool workflow.

Any future AI listing agent must not access the database or object store directly, must use allowlisted backend operations, validate ownership and fields, require explicit seller confirmation before publishing, and remain safe under prompt injection and retries.

## 7. Release blockers

Before commercial launch, the product owner must approve:
- payment provider and currency;
- payment state machine and webhook trust model;
- inventory reservation and concurrency policy;
- seller fulfillment, shipment and returns;
- cancellation, dispute and refund rules;
- tax, consumer protection and applicable legal review;
- seller moderation and fraud controls;
- reconciliation and audit reporting.

See [Point/Coin product specification](POINT_COIN_PRODUCT_SPEC.md) for a separate economic feature proposal. Marketplace payment must not assume Coin is the chosen payment rail.

## Verification and limitations

Change the price after opening the cart. Verify the [checkout result](../../backend/cmd/feed/marketplace.go#L91) against the server quote. Runtime tests: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
