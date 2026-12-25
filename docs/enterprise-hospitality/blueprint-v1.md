# Enterprise Hospitality Platform
## Enterprise architecture blueprint and implementation plan
**Version:** 1.0  
**Date:** 2026-12-25  
**Status:** Proposed architecture. Not yet production implementation.

## 1. Executive direction

Build a global, multi-tenant hospitality operating platform for restaurant groups, luxury hotels and cruise operators. The product unifies operational workflows and gives each customer a configurable AI operations workforce.

The platform should not be a collection of disconnected modules. It should share a common operational data model, identity and permissions layer, workflow engine, integration framework, audit trail, analytics layer and AI governance system.

**North-star outcome:** improve operating margin, service reliability, food and asset utilization, purchasing discipline and management visibility while reducing manual administration.

**Strategic choices**
- Markets: restaurants, hotels and cruise operators in parallel at the architecture level.
- Product: complete hospitality operating platform.
- First buyers: enterprise luxury hotels and cruise operators.
- AI authority: AI recommends and prepares actions; humans approve spending and other reserved decisions.
- Scale: global-ready foundations from day one; staged commercial rollout.
- Competitive principle: study established products and public workflows, then differentiate through better unification, usability, automation, measurable outcomes and deployment flexibility. Do not copy proprietary code, confidential data, protected designs or branding.

## 2. Product architecture: shared core, industry packs

### Shared platform services
1. **Identity and access:** organizations, users, teams, roles, property/vessel scopes, SSO, MFA, SCIM-ready provisioning and service identities.
2. **Tenant and organizational hierarchy:** enterprise group → brand → property or vessel → department → outlet / kitchen / galley → storeroom / warehouse.
3. **Operational master data:** items, units, recipes, menus, suppliers, contracts, locations, equipment, employees, cost centres, tax and currency settings.
4. **Workflow and approvals:** configurable policies, approval chains, delegations, escalation timers and evidence attachments.
5. **Inventory and procurement ledger:** immutable movement history, stock positions, requisitions, purchase orders, receiving, transfers, counts, returns and supplier credits.
6. **Integration hub:** versioned APIs, webhooks, event subscriptions, import/export, connector health and retry/dead-letter handling.
7. **Analytics and reporting:** operational dashboards, financial summaries, variance analysis, forecasts and cross-property comparisons.
8. **AI workforce control plane:** agent registry, task queues, schedules, event triggers, tool permissions, budgets, evaluations, approvals and audit.
9. **Audit and compliance:** append-only records of important actions, approvals, policy versions, data exports and agent decisions.
10. **Localization:** language, time zone, local calendars, units, tax rules, currencies, accounting periods and regional data residency configuration.

### Product domains
- Inventory, stock control and transfers
- Purchasing, supplier management and contract pricing
- Recipe, menu, food cost and allergen management
- Production planning, prep sheets and kitchen execution
- Waste, spoilage, expiry and sustainability
- Food safety, temperature logs, inspections and corrective actions
- Labour planning, task management and shift handovers
- Maintenance, equipment and work orders
- Guest experience and service recovery workflows
- Finance integrations, cost allocation and management reporting
- Executive portfolio intelligence
- Cruise provisioning and fleet operations

Each domain should be independently deployable as a bounded module but use shared identity, master data, events and audit services.

## 3. Multi-tenant and global design

### Tenant isolation
Use a shared control plane with tenant-scoped data access. Every business record must carry an organization/tenant identifier and, where relevant, property, vessel, outlet and location identifiers. Enforce authorization in the database and service layer, not only in the user interface.

Recommended rollout:
- Start with PostgreSQL/Supabase for the prototype and early pilot.
- Use row-level security, explicit tenant-scoped policies, tested role grants and audit logging.
- Keep a migration path open for dedicated databases or regional deployments for large customers with contractual isolation or residency requirements.
- Never expose database service-role credentials in browser code.
- Separate development, staging and production projects; use managed secrets and least-privilege service identities.

### Global operating model
- Store timestamps in UTC; retain each property's IANA time-zone identifier for display and business-day calculations.
- Store monetary amounts with currency codes and preserve source currency. Convert only for reporting using timestamped exchange-rate records.
- Use explicit unit-of-measure conversions with controlled precision.
- Model local tax, invoice and accounting rules as configuration, not hard-coded assumptions.
- Design regional deployment and data residency options before signing customers with residency requirements.
- Support intermittent connectivity for shipboard workflows through an offline-capable client, local encrypted queue, idempotent sync and conflict review. Do not treat offline sync as solved until tested under real shipboard conditions.

## 4. Canonical operational data model

Core entities:
- Organization, brand, property, vessel, department, outlet, kitchen, galley, storeroom and warehouse
- User, role, permission, team, approval policy and delegation
- Item, item category, unit, conversion, lot/batch, expiry and storage condition
- Supplier, supplier site, contract, catalogue item, price agreement and compliance document
- Requisition, purchase order, receipt, invoice reference, return and supplier credit
- Inventory balance projection and immutable inventory movement
- Recipe, ingredient, menu item, production batch and allergen declaration
- Waste event, stock count, variance, transfer and adjustment
- Equipment, maintenance work order, inspection and food-safety record
- Forecast, recommendation, task, approval, agent run and audit event

**Ledger rule:** stock is changed through recorded movements, never by silently overwriting a quantity. Balances are derived projections that can be reconciled against the movement ledger.

**Traceability rule:** important recommendations and actions must retain source data references, policy version, model/agent version, reasoning summary, confidence, proposed impact, human decision and outcome.

## 5. AI workforce and governance

### Initial department structure
- **Chief of Staff agent:** coordinates priorities, dependencies and cross-department work; cannot override domain permissions.
- **Inventory Operations agent:** monitors stock, expiry, variance, counts and transfers.
- **Procurement Intelligence agent:** prepares replenishment proposals, compares approved suppliers and flags contract or price deviations.
- **Food Cost and Menu agent:** analyses recipe cost, yield, menu contribution and waste.
- **Forecasting agent:** estimates demand using occupancy, covers, passenger/crew counts, menus, events, seasonality and historical consumption.
- **Food Safety agent:** checks missing records, overdue tasks and threshold exceptions; never suppresses safety alerts.
- **Maintenance agent:** prioritizes preventive work and flags critical equipment risk.
- **Finance and Performance agent:** prepares reconciliations, cost reports and KPI explanations.
- **Integration Reliability agent:** monitors connector health, failed events and data freshness.
- **Quality and Learning agent:** evaluates agent performance, feedback, policy compliance and regression tests.

Agents are logical roles, not unrestricted independent accounts. Every agent receives a scoped identity, explicit tools, approved data access, rate limits, spend limits and an owner.

### Decision rights
**Allowed without approval**
- Read authorized operational data.
- Generate forecasts, summaries, exception alerts and recommendations.
- Draft requisitions, purchase orders, work orders and tasks without submitting them.
- Run simulations and tests in non-production environments.
- Retry idempotent technical operations within bounded retry policy.

**Human approval required**
- Submit or change purchase orders and any action creating a financial commitment.
- Change supplier, contract, negotiated price or payment terms.
- Approve stock write-offs above configured thresholds.
- Change recipes, allergen declarations, food-safety thresholds or regulated procedures.
- Publish customer-facing or employee-facing policy changes.
- Export sensitive data, grant access, change roles or modify tenant security settings.
- Deploy agent policy/model/tool changes to production.

**Always prohibited**
- Bypass approval policies or impersonate a human approver.
- Change audit history or delete required evidence.
- Use one tenant's data to answer another tenant's query without explicit authorized aggregation.
- Expose secrets, credentials or personal data to unauthorized tools.
- Make autonomous payments or sign contracts under this initial authority model.

### Human feedback loop
Record feedback as structured events: recommendation ID, human decision, reason code, optional note, context snapshot, policy version and later outcome. Use feedback to improve future recommendations, but do not silently rewrite policies. Proposed rule changes must be tested, versioned, reviewed and approved before production activation.

### Continuous improvement cycle
1. Measure task success, recommendation acceptance, override reasons, financial impact, safety exceptions and tool failures.
2. Identify repeated error patterns and opportunities.
3. Draft a skill, routine, decision-rule or workflow change.
4. Run offline evaluation and regression tests against historical cases.
5. Obtain approval for production policy changes.
6. Release gradually, monitor impact and roll back if guardrails degrade.
7. Preserve the before/after evidence and human feedback.

## 6. Event-driven architecture

Use a transactional outbox pattern for business events so database changes and event publication remain consistent. Events should be versioned, tenant-scoped, idempotent and traceable.

Example events:
- inventory.item.low_stock
- inventory.count.variance_detected
- inventory.lot.expiry_approaching
- procurement.requisition.created
- procurement.purchase_order.awaiting_approval
- procurement.receipt.discrepancy_detected
- kitchen.production.forecast_updated
- food_safety.temperature.exception
- maintenance.work_order.overdue
- integration.connector.delivery_failed

Scheduled routines:
- Hourly: connector health, failed event retries, critical stock and safety exceptions.
- Daily: demand forecast, replenishment proposals, expiry review, variance summary and shift handover.
- Weekly: supplier performance, waste analysis, menu profitability, forecast accuracy and agent evaluation.
- Monthly: property/portfolio benchmarking, access review, cost trends and policy review.

Schedules must be configurable by tenant, property, vessel, local time zone and operating calendar. Critical safety events should be event-triggered, not dependent on a daily batch.

## 7. Integration strategy

Build an integration catalogue and adapter framework. Prioritize discovery and pilot validation before promising any named integration.

Likely integration categories:
- POS and restaurant management
- PMS, reservations and occupancy
- ERP, accounting and finance
- Payroll and workforce management
- Supplier catalogues, EDI and invoice systems
- KDS and kitchen production systems
- Cruise itinerary, passenger manifest and provisioning systems
- IoT temperature sensors and equipment telemetry
- Identity providers and enterprise data warehouses

Every connector needs documented ownership, supported objects, sync direction, latency target, authentication model, rate limits, error handling, reconciliation and certification tests. Prefer vendor-supported APIs and customer-authorized exports. Never depend on scraping or bypassing access controls.

## 8. Security, reliability and enterprise readiness

Baseline requirements before a production enterprise pilot:
- Threat model, data-flow map and tenant-isolation tests.
- MFA and SSO plan; role-based and scope-based access.
- Encryption in transit and at rest; secrets manager; key rotation.
- Immutable audit trail for privileged and financial actions.
- Backups with tested restore procedures and documented RPO/RTO.
- Monitoring, alerting, incident response and support ownership.
- Dependency scanning, code review, automated tests and release approvals.
- Data retention, deletion, export and privacy workflows.
- Penetration test and independent security review before broad enterprise rollout.
- Service-level objectives based on customer workflows, not marketing promises.

Do not claim certifications, compliance status or uptime guarantees until independently evidenced.

## 9. Delivery plan

### Phase 0: Discovery and product validation (weeks 1–4)
Deliverables:
- Interview 8–12 target operators across luxury hotels, restaurant groups and cruise operations.
- Map current workflows, systems, approval policies and baseline KPIs.
- Select one beachhead workflow with high pain and measurable ROI.
- Create competitive capability matrix from public product documentation and customer interviews.
- Confirm pilot sponsor, data access, success criteria and integration constraints.

Gate: at least one design partner agrees to a scoped pilot and provides a real workflow/data sample under appropriate permissions.

### Phase 1: Enterprise foundation (weeks 5–10)
Deliverables:
- Tenant and organizational hierarchy.
- Identity, roles, scoped permissions and approval workflow.
- Shared master data and movement ledger.
- Event/outbox framework and audit events.
- API conventions, integration registry and observability.
- Supabase schema hardening, RLS tests and environment separation.
- CI checks, migration tests and backup/restore runbook.

Gate: automated tenant-isolation, permissions, migration and audit tests pass.

### Phase 2: Operational MVP (weeks 11–18)
Deliverables:
- Inventory, counts, transfers, receiving and adjustments.
- Supplier catalogue and requisition workflow.
- Purchase-order draft and human approval.
- Recipe/food-cost and waste capture for selected pilot scope.
- Dashboard for stock value, variance, waste, stockouts and purchasing.
- One or two customer-authorized integrations selected with the design partner.

Gate: pilot users complete the target workflow end-to-end and baseline comparisons are available.

### Phase 3: AI operations (weeks 19–26)
Deliverables:
- Inventory, procurement and forecasting agents.
- Recommendation explanations and evidence links.
- Approval queue and decision audit.
- Scheduled routines and event-triggered exceptions.
- Feedback capture, evaluation suite and rollback controls.

Gate: agents improve defined operational metrics without increasing safety, compliance or approval exceptions.

### Phase 4: Multi-property and cruise readiness (months 7–12)
Deliverables:
- Portfolio dashboards and inter-property benchmarking.
- Multi-currency, localization and regional deployment options.
- Cruise provisioning model for vessel, voyage, itinerary, passenger/crew counts, galleys and ship stores.
- Offline-first workflow prototype and sync conflict resolution.
- Fleet-level demand and supplier planning.

Gate: shipboard offline and sync tests pass in a representative operational trial before relying on the feature at sea.

### Phase 5: Enterprise scale (year 2 onward)
Deliverables:
- Additional ERP/PMS/POS/KDS and cruise connectors.
- Advanced workforce, maintenance, food safety and guest operations modules.
- Enterprise SSO/SCIM, data warehouse exports and dedicated tenancy options.
- Regional operations, customer support and formal security assurance.
- Marketplace and partner integration programme.

## 10. Pilot scorecard

Capture a 4–8 week baseline before setting targets. Targets below are initial hypotheses, not promises.

| Metric | Initial target hypothesis | Measurement |
|---|---:|---|
| Inventory count time | Reduce 40% | Staff hours per count cycle |
| Inventory variance | Reduce 20% | Absolute variance / book value |
| Food waste | Reduce 15% | Waste cost per cover or occupied room |
| Stockouts | Reduce 30% | Stockout incidents per outlet/week |
| Purchasing price variance | Reduce 5% | Actual vs approved contract price |
| Forecast accuracy | Improve 10 percentage points | WAPE or agreed forecast error |
| Requisition-to-approval time | Reduce 30% | Median elapsed time |
| Agent recommendation acceptance | Establish baseline, then improve | Accepted / reviewed recommendations |
| Agent-caused policy violations | 0 critical | Audited policy violations |
| Integration reliability | ≥99% successful event processing after retries | Delivered / eligible events |

For cruise operations, add provisioning accuracy per passenger-day, emergency purchase frequency, spoilage by voyage, port-call replenishment readiness and offline sync reconciliation rate.

## 11. Commercial and go-to-market plan

Do not attempt to sell every module to every segment at once. Keep the architecture broad, but sell a specific business outcome.

Suggested initial offer:
- **Luxury hotel pilot:** inventory + procurement + food-cost intelligence across a small number of outlets.
- **Cruise pilot:** provisioning + inventory + voyage demand forecasting for one vessel or a controlled set of galleys.
- **Restaurant group pilot:** multi-location inventory + purchasing + waste/food-cost control.

Commercial model to validate:
- Platform subscription by property/vessel or operating scale.
- Module pricing for additional domains.
- Implementation and integration fees for enterprise deployments.
- Optional premium analytics and AI operations tier.
- Clearly defined support and service levels.

Do not publish fixed enterprise pricing until discovery establishes deployment effort, customer value, support cost and procurement expectations.

## 12. First 30 days: execution checklist

1. Keep the existing standalone inventory prototype as a sandbox; do not represent it as enterprise-ready.
2. Review and harden the existing inventory branch before any production use.
3. Create architecture decision records for tenancy, identity, ledger, events, approvals and AI permissions.
4. Interview operators and document the current-state workflow.
5. Choose one measurable pilot workflow and one design partner.
6. Define the canonical organization/property/vessel/location model.
7. Define role and approval matrices with a real customer.
8. Build a prototype KPI dashboard using sample or customer-authorized data.
9. Validate the first connector against vendor-supported interfaces.
10. Establish release gates, test coverage, incident ownership and data-handling rules.

## 13. Key risks and controls

- **Scope explosion:** stage modules and require a pilot outcome before expanding.
- **Weak tenant isolation:** automated cross-tenant access tests and independent review.
- **Poor master data:** onboarding validation, duplicate detection and ownership for item/supplier records.
- **Integration complexity:** connector certification and explicit support boundaries.
- **AI overreach:** scoped tools, human approvals, immutable audit and hard policy enforcement outside the model.
- **Cruise connectivity:** offline-first design with tested conflict handling; never assume continuous internet.
- **Unproven ROI:** baseline first, compare like-for-like and report realized rather than projected savings.
- **Competitive response:** differentiate through workflow unification, deployment flexibility, transparent ROI and operator usability.

## 14. Definition of success

The platform is ready to expand when a paid pilot demonstrates:
- Measurable financial or operational improvement against a documented baseline.
- Reliable use by frontline teams, not only executives.
- Safe, auditable human approval of financial and sensitive actions.
- Stable integration and tenant isolation.
- Repeatable onboarding that does not require bespoke engineering for every property.
- A credible expansion case from one property/vessel to a portfolio.

**Immediate next decision:** select the first beachhead workflow and secure a design partner. Global architecture is the foundation; customer evidence decides what we build first.
