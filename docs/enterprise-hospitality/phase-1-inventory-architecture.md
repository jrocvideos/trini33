# Phase 1 Architecture: Restaurant Food Inventory Intelligence
**Version:** 1.0  
**Status:** Architecture and build specification

## Mission and scope
Build a trusted inventory intelligence capability for restaurant food, hotel F&B outlets and future cruise galleys. Operators need to know what food is on hand, where it is, what it costs, what is being wasted, which menu items are profitable, and what needs warning or critical attention.

Included in Phase 1:
- Food ingredient catalogue, categories, SKU/barcode field, suppliers and units of measure.
- Organization → brand → property/vessel → outlet/kitchen/galley → storage location hierarchy.
- Receiving, consumption, transfers, counts, waste, returns and approved adjustments.
- Lot/batch tracking, received date and expiry/best-before date.
- Recipe/BOM ingredient mapping, recipe yield and portion size.
- Ingredient and recipe cost calculations.
- Menu selling price, estimated food cost, food gross profit and food gross margin.
- Warning and critical alerts with acknowledgement, assignment, resolution and audit.
- Dashboards and exports by outlet, property and organization.
- Scoped roles and human approval for financial commitments and sensitive adjustments.

Not included in first release:
- Autonomous purchase order submission or payments.
- Full accounting/ERP replacement.
- Unsupervised AI changes to stock, recipe costs, supplier prices, alert thresholds or menu prices.
- Full cruise offline sync. Preserve architectural compatibility, but design and field-test it separately.
- Labor, rent and overhead in food gross margin unless separately modelled and labelled as contribution margin.

## Core workflows

### Receive food
Select outlet/storage location, supplier and purchase reference; select ingredient; enter received quantity, purchase unit, unit price, currency, lot and expiry; normalize to base unit; record receipt and immutable movement; update valuation and affected recipe/menu cost; evaluate alerts.

### Consume food
Consumption may be entered manually, imported from POS/KDS, or calculated from fulfilled menu sales and approved recipe versions. Resolve the event to a menu item and recipe version, calculate ingredient deductions using yield and unit conversions, and create idempotent movements. Do not deduct stock when an order is merely placed. Use an agreed prepared/fulfilled event and deduplicate by source system plus event ID.

### Record waste
Capture ingredient or lot, quantity, reason, location, note/evidence and cost snapshot. Track the full waste taxonomy: spoilage, expired, preparation trim, overproduction, quality rejection, returned plates, damage and unknown. Include all food waste events in cost and rate reporting. Require manager approval above tenant-configured value/quantity thresholds. Phase 1 does not add a separate portion-control/yield-loss variance programme.

### Recipe and menu profitability
Maintain recipe ingredients, quantities, preparation yield and portion yield. Link menu items to a versioned recipe and selling price. Calculate:
- Recipe food cost = sum of normalized ingredient quantities × applicable ingredient unit costs, adjusted for yield.
- Portion food cost = recipe batch food cost ÷ sellable portions.
- Food gross profit = menu selling price − portion food cost.
- Food gross margin % = (menu selling price − portion food cost) ÷ menu selling price × 100.

These are food-cost metrics, not full net profit. Exclude labor, rent, utilities, tax and payment fees unless explicitly modelled and labelled.

## Warning and critical alert policy

Severity is deterministic and policy-driven. AI may explain and prioritize alerts, but it must not downgrade, suppress or rewrite a critical rule outcome.

Warning examples:
- Stock at or below reorder/par level.
- Ingredient forecast to run short within configured lead time.
- Lot approaching expiry within warning window.
- Waste cost/rate above warning threshold.
- Food gross margin below target or declining materially.
- Missing supplier price, recipe mapping or stale cost data.

Critical examples:
- Ingredient out of stock or projected to stock out before replenishment.
- Lot expired or critical expiry threshold breached.
- Critical storage/temperature exception from an approved sensor/workflow.
- Waste or inventory variance exceeds critical financial threshold.
- Menu food gross margin below a tenant-defined critical floor.
- Required data is stale enough to make a critical decision unsafe.

Thresholds are configurable by organization, property and item/menu item, with inheritance and override history. Safety thresholds require authorized human changes and audit records.

Alert lifecycle: open → acknowledged → assigned → resolved. Snoozing may be permitted for non-safety alerts only. Critical safety alerts cannot be silently snoozed or closed without corrective-action evidence. Store rule/version, severity, observed value, threshold, source references, timestamps, owner, acknowledgement and resolution evidence.

## Data model

Use UUID keys, timestamptz timestamps, explicit tenant scope, foreign keys, numeric quantity precision and amount plus ISO currency code for monetary values.

### Organization and access
- organizations
- brands
- properties (IANA timezone and default currency)
- outlets
- storage_locations
- memberships and scoped roles/permissions

A cruise vessel can initially be represented as an operating property type, with voyage and itinerary extensions later.

### Food master data
- food_items: tenant, SKU, name, category, base unit, tracking flags and active state.
- units_of_measure: unit code, dimension and precision.
- unit_conversions: from/to unit, factor, approval/source and effective dates.
- suppliers and supplier_catalogue_items.
- item_cost_layers: received lot, quantity remaining, unit cost, currency and receipt date.
- lots: item, supplier lot, received date, expiry date, status and location.

### Inventory ledger
- inventory_movements: immutable event with tenant, outlet/location, item, lot, movement type, signed base quantity, unit cost snapshot, currency, source system, source reference, idempotency key, actor and timestamp.
- inventory_balances: rebuildable projection by item/location/lot.
- stock_counts and stock_count_lines.
- waste_events: reason, quantity, cost snapshot, evidence and approval reference.
- transfers: from/to locations and linked movement IDs.

Never silently overwrite stock. Correct mistakes with reversing/correcting movements while preserving the original. Every write path must be atomic and idempotent.

### Recipes and profitability
- recipes and versioned recipe_versions.
- recipe_ingredients: item, quantity, unit and preparation/yield factors.
- menu_items: outlet, name, selling price, currency and active dates.
- menu_item_recipe_map: menu item to recipe version and portion/yield.
- cost_calculations: inputs, costing policy/version, food cost, gross profit, gross margin, currency and calculated timestamp.

### Alerts and audit
- alert_rules: scope, metric, operator, threshold, severity, evaluation window, enabled state and version.
- alerts: observed values, rule version, severity, status, source references, ownership and timestamps.
- alert_actions: acknowledgement, assignment, snooze, resolution and evidence.
- audit_events: actor/agent, action, target, before/after references, reason, timestamp and correlation ID.

## Costing policy
For Phase 1, weighted average cost is the selected and fixed costing method. Maintain cost layers and immutable receipt prices so a future phase can add FIFO if customer requirements justify it, but do not build a selectable costing-method control into the Phase 1 release.

Preserve purchase currency and source price. Do not mix currencies without explicit timestamped FX conversion. Cost consumption and waste using the configured method and record a cost snapshot. Recalculate affected recipe/menu costs when new receipts or approved price changes arrive. Display cost freshness and missing-data warnings. Never present estimates as realized accounting profit.

## Service architecture
- Web application: inventory, recipes, menu margins, alerts and approvals.
- Supabase/PostgreSQL: transactional data, RLS, constraints and audit.
- Server-side domain functions: receiving, consumption, waste, transfers, cost calculations and alert evaluation.
- Event/outbox worker: reliable publication, retries and idempotent handling.
- Notification adapters: show alerts in the dashboard and deliver email and push notifications for configured warning/critical rules. Respect tenant notification preferences, recipient scopes, quiet-hour policies for non-safety alerts, consent and delivery status. Critical alerts follow the configured urgent delivery policy.
- Integration adapters: POS/KDS imports, supplier feeds and approved exports.
- AI recommendation service: scoped read access to summarize exceptions and draft actions. It does not own ledger writes or approvals.

Do not connect production data until Supabase Auth, tenant scoping, RLS and server-side write paths have been reviewed and tested. Never place service-role credentials in browser code.

## Roles and authority
Roles: organization owner/admin, property/vessel administrator, F&B director, outlet manager, inventory manager, receiver, kitchen staff, finance/auditor, read-only executive and scoped service/agent identity.

AI may read authorized data, calculate, alert, explain and draft. Human approval is required for purchase orders, supplier/contract changes, financial commitments, high-value write-offs, recipe/allergen changes, price changes, threshold changes, access grants and production policy changes. Staff may submit operational records within role limits. Adjustments above threshold require manager approval. Enforce tenant scope in RLS and server-side functions, not only UI filters.

## Dashboards
Executive/portfolio: inventory value by property/outlet/category, food waste cost/rate, estimated food gross margin, critical/warning alerts, stockouts, purchasing variance, data freshness and integration health.

Outlet manager: on-hand, par, reorder and projected days of stock, expiring lots, waste log, cost increases, margin declines, alerts, count variance and pending approvals.

Kitchen/receiver: fast mobile receive, count, usage and waste entry; ingredient lookup and lot/expiry capture.

## Acceptance criteria
1. Users only access authorized tenant/property/outlet/location records.
2. Receiving, consumption, waste, transfer and count adjustments create traceable ledger entries.
3. Duplicate integration events never create duplicate stock movements.
4. Balances can be rebuilt from ledger and reconcile to projections.
5. Quantities normalize through validated unit conversions.
6. Food cost and gross margin match independently verified test cases.
7. Warning and critical alerts are deterministic, explainable and auditable.
8. Critical alerts cannot be silently suppressed by AI.
9. AI cannot submit purchases or perform restricted changes.
10. Dashboards show data freshness, currency and calculation definitions.
11. Automated tests cover isolation, roles, ledger invariants, costing, alerts and idempotency.
12. Backup/restore and incident runbook exist before a live enterprise pilot.

## Pilot metrics
Capture a 4–8 week baseline: food waste cost per cover/occupied room; food cost percentage by menu item/outlet; gross margin by menu item/category; inventory variance as percentage of stock value; stockout incidents; count time; expiry waste; alert acknowledgement time; and completeness of movement source/actor/unit data. Agree targets after baseline. Do not promise savings before measurement.

## Decisions to validate with design partner
- Confirm weighted-average cost inputs and reconciliation with the customer's finance policy; weighted average remains the Phase 1 method.
- POS/KDS/PMS source of truth for sales and fulfilled orders.
- Recipe source of truth and recipe-change ownership.
- Whether selling prices include or exclude tax for margin reporting.
- Alert thresholds, email/push recipients, delivery preferences and escalation rules.
- Lot/expiry requirements by ingredient category.
- Offline count requirements in the pilot.
- Currency, language, timezone and data residency requirements.

## Build order
1. Domain model and tenant/access model.
2. Auth, membership, RLS and isolation tests.
3. Ingredient catalogue, units and supplier references.
4. Immutable ledger, receiving, counts, waste and transfers.
5. Lot/expiry and cost layers.
6. Recipe versions and menu mapping.
7. Food cost and gross margin calculation service.
8. Warning/critical alert rules and lifecycle.
9. Dashboards, exports and audit views.
10. One validated POS/KDS integration and pilot evaluation.

**Release gate:** no live enterprise onboarding until access isolation, ledger integrity, costing accuracy, critical-alert behavior, backup/restore and support readiness pass documented tests.
