-- Read-only verification queries for Inventory Engine Foundation v1.
-- Run after applying the migration in a disposable/staging Supabase project.
-- These checks report failures as rows. An empty result set means the checked
-- invariant passed. They do not replace authenticated multi-tenant integration tests.

-- 1) Required tables have RLS enabled.
with required(table_name) as (
  values
    ('organizations'),('brands'),('properties'),('outlets'),('storage_locations'),
    ('inventory_memberships'),('food_items'),('unit_conversions'),('suppliers'),
    ('supplier_catalogue_items'),('inventory_lots'),('inventory_movements'),
    ('inventory_balances'),('units_of_measure')
)
select 'RLS_DISABLED' as failure, r.table_name
from required r
join pg_class c on c.relname = r.table_name
join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
where c.relrowsecurity = false;

-- 2) Authenticated and anonymous roles must not have direct ledger/balance DML.
select 'UNSAFE_TABLE_PRIVILEGE' as failure, grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('inventory_movements','inventory_balances')
  and grantee in ('anon','authenticated')
  and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE');

-- 3) Ledger and projection must reconcile exactly, including NULL lot buckets.
with ledger as (
  select organization_id, storage_location_id, food_item_id, lot_id,
         sum(quantity_delta_base)::numeric(20,6) as qty
  from public.inventory_movements
  group by organization_id, storage_location_id, food_item_id, lot_id
),
projection as (
  select organization_id, storage_location_id, food_item_id, lot_id,
         quantity_on_hand_base::numeric(20,6) as qty
  from public.inventory_balances
)
select 'LEDGER_PROJECTION_MISMATCH' as failure,
       coalesce(l.storage_location_id,p.storage_location_id) as storage_location_id,
       coalesce(l.food_item_id,p.food_item_id) as food_item_id,
       coalesce(l.lot_id,p.lot_id) as lot_id,
       l.qty as ledger_qty, p.qty as projected_qty
from ledger l
full join projection p
  on p.storage_location_id = l.storage_location_id
 and p.food_item_id = l.food_item_id
 and p.lot_id is not distinct from l.lot_id
where l.qty is distinct from p.qty;

-- 4) No negative stock buckets.
select 'NEGATIVE_STOCK' as failure, storage_location_id, food_item_id, lot_id,
       quantity_on_hand_base
from public.inventory_balances
where quantity_on_hand_base < 0;

-- 5) Duplicate idempotency keys must be impossible.
select 'DUPLICATE_IDEMPOTENCY_KEY' as failure,
       organization_id, source_system, idempotency_key, count(*) as copies
from public.inventory_movements
group by organization_id, source_system, idempotency_key
having count(*) > 1;

-- 6) Confirm immutable ledger trigger is installed.
select 'IMMUTABILITY_TRIGGER_MISSING' as failure
where not exists (
  select 1 from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relname = 'inventory_movements'
    and t.tgname = 'inventory_movements_immutable' and not t.tgisinternal
);

-- 7) Confirm unit conversion dimension mismatch is not represented by approved rows.
select 'INVALID_APPROVED_CONVERSION' as failure,
       c.organization_id, c.from_unit, c.to_unit
from public.unit_conversions c
join public.units_of_measure f on f.code = c.from_unit
join public.units_of_measure t on t.code = c.to_unit
where c.approved and f.dimension <> t.dimension;
