# Phase 1 Implementation Backlog: Restaurant Food Inventory Intelligence
**Status:** Proposed work breakdown. GitHub issues are the execution source of truth once created.

## EPIC 1 — Domain foundations and tenant security
- [ ] Define organization → brand → property/vessel → outlet → storage location hierarchy.
- [ ] Define tenant-scoped membership, roles and permissions.
- [ ] Add Supabase Auth and invite/membership onboarding.
- [ ] Replace location-only assumptions with tenant-scoped policies.
- [ ] Add automated cross-tenant and role-permission tests.
- [ ] Review and correct existing RLS policies and security-definer functions.
**Exit:** unauthorized cross-tenant reads/writes are blocked by automated tests.

## EPIC 2 — Food catalogue and inventory ledger
- [ ] Design food item categories, base units, conversions and supplier references.
- [ ] Add receiving with quantity, unit price, currency, lot and expiry.
- [ ] Implement immutable movements for receive, consume, waste, transfer, count and approved adjustment.
- [ ] Add idempotency keys for manual and imported events.
- [ ] Add rebuildable balance projections and reconciliation tests.
- [ ] Add lot-level traceability and expiry tracking.
**Exit:** balances reconcile to the ledger and duplicate events never double-count stock.

## EPIC 3 — Waste and food cost
- [ ] Define the full Phase 1 waste taxonomy and evidence requirements: spoilage, expired, preparation trim, overproduction, quality rejection, returned plates, damage and unknown. Include every category in waste cost/rate reporting; portion-control/yield-loss variance is a later enhancement.
- [ ] Record waste cost snapshots and manager approval thresholds.
- [ ] Define recipe versions, ingredient quantities, preparation yield and portion yield.
- [ ] Implement and test weighted-average cost calculation, the confirmed Phase 1 method. Retain source receipt/cost layers for traceability and possible future FIFO extension; do not build a costing-method selector in Phase 1.
- [ ] Add menu selling price, currency and tax treatment metadata.
- [ ] Calculate food cost, food gross profit and food gross margin.
- [ ] Add test fixtures with independently calculated expected results.
**Exit:** finance/F&B stakeholders sign off on definitions and sample calculations.

## EPIC 4 — Warning and critical alerts
- [ ] Define configurable warning/critical rule schema and inheritance.
- [ ] Implement deterministic stock, expiry, waste, margin and data-freshness rules.
- [ ] Add alert lifecycle: open, acknowledged, assigned, snoozed where permitted, resolved.
- [ ] Add dashboard alerts plus email and push notification adapters, tenant recipient preferences, delivery status and retry handling.
- [ ] Define urgent delivery behavior for critical alerts and quiet-hour behavior for non-safety warnings.
- [ ] Ensure critical safety alerts cannot be downgraded or silently dismissed.
- [ ] Add audit records for rule changes and alert actions.
**Exit:** alert test cases produce expected severity and retain complete evidence.

## EPIC 5 — Dashboards and operator experience
- [ ] Executive dashboard: value, waste, margin, stockouts and alert exposure.
- [ ] Outlet dashboard: stock on hand, par, expiry, variance and pending actions.
- [ ] Mobile-friendly receive/count/waste workflows.
- [ ] Search, filters, exports and drill-through to source records.
- [ ] Show currency, weighted-average costing method, freshness and metric definitions.
- [ ] Surface warning/critical alert counts and notification delivery status.
**Exit:** pilot users can complete core workflows without spreadsheet workarounds.

## EPIC 6 — Integrations and AI recommendations
- [ ] Select pilot POS/KDS source and confirm vendor-supported integration path.
- [ ] Define versioned event contract and outbox/retry handling.
- [ ] Map fulfilled menu sales to recipe versions and inventory deductions.
- [ ] Build read-only inventory exception summarizer.
- [ ] Draft reorder proposals for human review only.
- [ ] Add recommendation evidence, confidence, feedback reason and outcome capture.
- [ ] Add regression evaluation for recommendation quality and policy compliance.
**Exit:** imported consumption is idempotent and AI cannot submit purchases or alter protected records.

## EPIC 7 — Production readiness and pilot
- [ ] CI migration, type, unit, integration and security test gates.
- [ ] Monitoring, alerting, backup/restore and incident runbooks.
- [ ] Data migration and onboarding checklist.
- [ ] 4–8 week baseline measurement plan.
- [ ] Pilot training and support plan.
- [ ] Pilot acceptance review and measured-results report.
**Exit:** documented sign-off on security, reliability, usability and KPI baseline.

## Dependencies
1. Tenant model and Auth precede production data entry.
2. Units and item master precede receipts, recipes and costing.
3. Ledger precedes balances, waste analytics and integrations.
4. Recipe/version mapping precedes sales-based consumption and menu margin.
5. Costing policy precedes margin alerts.
6. Alert rules and audit precede automated notifications.
7. Integration and baseline data precede ROI claims.

## Definition of done for every issue
- Acceptance criteria are testable.
- Tenant scope and permission checks are explicit.
- Data changes are auditable and idempotent where relevant.
- Errors and retries are defined.
- Tests cover normal, boundary and unauthorized cases.
- Documentation and migration/rollback steps are included.
- No financial or safety-sensitive action is delegated to AI without a human approval path.

## First sprint recommendation
1. Tenant hierarchy and Auth/RLS review.
2. Food item and unit-of-measure model.
3. Inventory ledger invariants and movement tests.

Do not begin AI purchasing automation until these foundations pass.
