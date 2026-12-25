# Inventory Engine Foundation v1

This implementation branch adds the first real database engine for the hospitality inventory platform.

## Included
- Organization → brand → property → outlet → storage location hierarchy.
- Tenant-scoped memberships with role and optional property/outlet scope.
- PostgreSQL Row Level Security (RLS) read/write policies.
- Food catalogue, suppliers, supplier catalogue links and base units.
- Approved, organization-specific unit conversions. Cross-dimension conversions are rejected.
- Lot metadata for traceability and expiry tracking.
- Append-only inventory movement ledger.
- Rebuildable balance projection maintained by a database trigger.
- Idempotent movement RPC, atomic two-leg transfer RPC and compensating reversal RPC.
- Browser-side service wrappers that call RPCs rather than writing ledger/balance tables directly.

## Apply locally
Requires Supabase CLI and a disposable development project. Supabase Postgres must support PostgreSQL 15+ for the NULLS NOT DISTINCT balance key.

```bash
supabase link --project-ref YOUR_DEV_PROJECT_REF
supabase db push
```

Do not point this migration at production until the security and database test gates below pass.

## Environment
Set only the public client values in the browser:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_ANON_KEY`

Never put a Supabase service-role key in Vite/browser environment variables.

## Provisioning
Organization, hierarchy and membership creation are intentionally not exposed to ordinary authenticated browser clients. Provision the first organization owner using a trusted administrator workflow or a reviewed server-side onboarding function. Then add scoped memberships.

Example membership scopes:
- Organization-wide: property_id and outlet_id are NULL.
- Property-scoped: property_id is set, outlet_id is NULL.
- Outlet-scoped: both property_id and outlet_id are set.

## Unit conversion
Every food item has a base unit. Conversion factors are organization-specific and must be approved by an organization owner/admin. Conversion rows are append-only and effective-dated. The factor means:

`quantity_in_to_unit = quantity_in_from_unit × factor`

For example, a validated kg → g conversion uses factor 1000. Volume-to-mass conversions are intentionally blocked unless a future density/ingredient-specific conversion model is approved.

## Ledger contract
- Quantities passed to the RPC are positive; movement type determines the sign.
- `receipt`, `transfer_in`, `adjustment_in` add stock.
- `consumption`, `waste`, `transfer_out`, `adjustment_out` remove stock.
- A replay with the same organization/source/idempotency key returns the original movement if the payload matches. A mismatched replay is rejected.
- Ledger rows cannot be updated or deleted. Correct mistakes with `reverse_inventory_movement` and a new movement.
- Balance rows are projections, not the source of truth.
- Transfers create paired outbound/inbound rows in one transaction. Lot-tracked transfers create a corresponding destination lot record.
- Unit conversions and ledger history are append-only; changes are recorded as new effective-dated rows or compensating movements.

## Client boundary
Use `src/inventory-api.js` for catalogue reads/writes, balance reads and ledger RPC calls. Do not write `inventory_movements` or `inventory_balances` directly from the browser. Do not expose service-role credentials.

## Important pilot limitation
This foundation does not yet implement weighted-average cost layer valuation, approval workflow for high-value write-offs, alerting, POS/KDS consumption ingestion, a scheduled reconciliation job, or automated end-to-end tests. Cost snapshots are captured when supplied, but are not yet computed by a costing service. Do not claim production readiness.

## Required validation before live data
1. Apply to a disposable Supabase project.
2. Run `supabase/verification/inventory_engine_checks.sql` and resolve every returned failure row.
3. Run authenticated integration tests for cross-tenant and property/outlet scope isolation for every role.
4. Verify no authenticated user can insert/update/delete ledger rows or write balances directly.
5. Verify negative stock is rejected under concurrent requests.
6. Verify idempotency on duplicate and conflicting payloads.
7. Verify transfer atomicity, lot traceability and reversal behavior.
8. Verify unit conversion, inverse conversion and dimension mismatch cases.
9. Rebuild balances from the ledger and compare every key.
10. Test backup/restore and migration rollback in staging.
11. Obtain an independent security review before enterprise onboarding.
