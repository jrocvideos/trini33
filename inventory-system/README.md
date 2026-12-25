# Kitchen Inventory System

A standalone, optional inventory application. It lives in its own folder and does not modify or import the existing KDS. It can run independently and can later connect to the KDS through the documented API/database contract.

## Features
- Ingredient and supply register with SKU, category, unit, on-hand quantity, par level, unit cost and supplier.
- Search, category filters, low-stock view and inventory valuation.
- Stock receiving, usage, waste and manual adjustments with an immutable movement ledger.
- Supabase persistence with row-level security; demo mode works locally without credentials.
- CSV export and clear integration boundaries.

## Run locally
```bash
cd inventory-system
npm install
cp .env.example .env
# Add your Supabase URL and anon key to .env to enable persistence.
npm run dev
```
Open the local URL printed by Vite.

Without Supabase credentials the app runs in browser-memory demo mode. Demo changes are not durable and are cleared on refresh.

## Supabase setup
1. Create a Supabase project.
2. Open SQL Editor and run `supabase/schema.sql`.
3. Copy the project URL and anon/public key into `.env`.
4. Never put a service-role key in this frontend.

The schema enables RLS and scopes data by `location_id`. For a single-location pilot, create a location and membership using the SQL editor as project owner, then add inventory items through the app after wiring authentication. The starter frontend deliberately does not ship an insecure shared login or hard-coded tenant.

## KDS integration (optional)
The inventory module is intentionally decoupled. Integrate later through:
- Shared Supabase project and location IDs, or
- A server-to-server API/webhook that submits idempotent inventory movements.

Recommended event contract:
```json
{
  "event_id": "unique-order-or-event-id",
  "event_type": "recipe_consumption",
  "location_id": "uuid",
  "source": "kds",
  "source_ref": "order-id",
  "occurred_at": "ISO-8601",
  "lines": [{"item_id": "uuid", "quantity": 1.5, "unit": "kg"}]
}
```
Only deduct stock when the KDS marks the order as prepared/fulfilled, not merely when it is placed. Map recipe ingredients to inventory items and normalize units before posting. Enforce event idempotency to prevent duplicate deductions.

## Authority and safety
This starter records stock movements and calculates reorder suggestions. It does not place supplier orders, spend money, alter KDS orders, or automatically write off stock. Require manager approval for purchases, large adjustments and negative stock. Keep service-role credentials server-side.

## Next production steps
- Add Supabase Auth and invite-based membership.
- Add supplier and purchase-order workflows.
- Add recipe/BOM mapping and KDS webhook receiver.
- Add scheduled low-stock notifications and audit dashboards.
