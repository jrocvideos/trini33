-- Inventory Engine Foundation v1
-- Apply with Supabase CLI: supabase db push
-- This migration deliberately does not alter or delete the legacy prototype tables.
begin;

create extension if not exists pgcrypto;

-- ---------- Organization and operating hierarchy ----------
create table if not exists public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 180),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
  default_currency char(3) not null default 'CAD',
  created_at timestamptz not null default now()
);

create table if not exists public.brands (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null check (length(trim(name)) between 1 and 180),
  created_at timestamptz not null default now(),
  unique (organization_id, name),
  unique (id, organization_id)
);

create table if not exists public.properties (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  brand_id uuid,
  name text not null check (length(trim(name)) between 1 and 180),
  property_type text not null default 'restaurant'
    check (property_type in ('restaurant','hotel','cruise_vessel','warehouse')),
  timezone text not null default 'UTC',
  default_currency char(3) not null default 'CAD',
  created_at timestamptz not null default now(),
  unique (id, organization_id),
  foreign key (brand_id, organization_id) references public.brands(id, organization_id)
);

create table if not exists public.outlets (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  name text not null check (length(trim(name)) between 1 and 180),
  created_at timestamptz not null default now(),
  unique (id, organization_id),
  foreign key (property_id, organization_id) references public.properties(id, organization_id)
);

create table if not exists public.storage_locations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  outlet_id uuid not null,
  name text not null check (length(trim(name)) between 1 and 180),
  location_type text not null default 'storeroom'
    check (location_type in ('storeroom','walk_in','freezer','dry_store','bar','galley','kitchen','other')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (id, organization_id),
  foreign key (property_id, organization_id) references public.properties(id, organization_id),
  foreign key (outlet_id, organization_id) references public.outlets(id, organization_id)
);

-- Memberships are provisioned by an organization administrator or trusted
-- onboarding process. A user cannot grant themselves a role through RLS.
create table if not exists public.inventory_memberships (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  property_id uuid,
  outlet_id uuid,
  role text not null check (role in (
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver','kitchen_staff','finance_auditor','executive_readonly'
  )),
  created_at timestamptz not null default now(),
  foreign key (property_id, organization_id) references public.properties(id, organization_id),
  foreign key (outlet_id, organization_id) references public.outlets(id, organization_id),
  check (outlet_id is null or property_id is not null)
);
create index if not exists inventory_memberships_user_scope
  on public.inventory_memberships(user_id, organization_id, property_id, outlet_id);

-- ---------- Food catalogue and units ----------
create table if not exists public.units_of_measure (
  code text primary key check (code ~ '^[a-z][a-z0-9_]{0,19}$'),
  display_name text not null,
  dimension text not null check (dimension in ('mass','volume','count','length')),
  precision_scale smallint not null default 3 check (precision_scale between 0 and 6),
  active boolean not null default true
);

insert into public.units_of_measure(code,display_name,dimension,precision_scale) values
 ('g','Gram','mass',3),('kg','Kilogram','mass',3),('mg','Milligram','mass',3),
 ('ml','Millilitre','volume',3),('l','Litre','volume',3),
 ('each','Each','count',3),('portion','Portion','count',3),
 ('case','Case','count',3),('bottle','Bottle','count',3),
 ('cm','Centimetre','length',2),('m','Metre','length',3)
on conflict (code) do nothing;

create table if not exists public.unit_conversions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  from_unit text not null references public.units_of_measure(code) on delete restrict,
  to_unit text not null references public.units_of_measure(code) on delete restrict,
  factor numeric(24,12) not null check (factor > 0),
  approved boolean not null default false,
  source_note text not null,
  effective_from timestamptz not null default now(),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check (from_unit <> to_unit),
  unique (organization_id, from_unit, to_unit, effective_from)
);
create index if not exists unit_conversions_lookup
  on public.unit_conversions(organization_id, from_unit, to_unit, approved, effective_from desc);

create or replace function public.inventory_reject_conversion_mutation()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'Approved conversion history is append-only. Add a new effective-dated conversion.';
end;
$$;
drop trigger if exists unit_conversions_append_only on public.unit_conversions;
create trigger unit_conversions_append_only
before update or delete on public.unit_conversions
for each row execute function public.inventory_reject_conversion_mutation();

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null check (length(trim(name)) between 1 and 180),
  supplier_code text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (id, organization_id),
  unique (organization_id, supplier_code)
);

create table if not exists public.food_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  sku text,
  barcode text,
  name text not null check (length(trim(name)) between 1 and 180),
  category text not null,
  base_unit text not null references public.units_of_measure(code) on delete restrict,
  default_supplier_id uuid,
  track_lot boolean not null default false,
  track_expiry boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, organization_id),
  unique (organization_id, sku),
  foreign key (default_supplier_id, organization_id) references public.suppliers(id, organization_id)
);
create index if not exists food_items_org_name on public.food_items(organization_id, name);

create table if not exists public.supplier_catalogue_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  supplier_id uuid not null,
  food_item_id uuid not null,
  supplier_sku text,
  purchase_unit text not null references public.units_of_measure(code) on delete restrict,
  pack_quantity numeric(18,6) not null default 1 check (pack_quantity > 0),
  last_quoted_price numeric(18,6) check (last_quoted_price >= 0),
  currency char(3),
  updated_at timestamptz not null default now(),
  foreign key (supplier_id, organization_id) references public.suppliers(id, organization_id),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  unique (organization_id, supplier_id, food_item_id)
);

-- ---------- Lots, ledger and balance projection ----------
create table if not exists public.inventory_lots (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  food_item_id uuid not null,
  storage_location_id uuid not null,
  supplier_id uuid,
  supplier_lot_code text,
  received_at timestamptz not null default now(),
  expires_on date,
  status text not null default 'active' check (status in ('active','quarantined','expired','depleted')),
  created_at timestamptz not null default now(),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  foreign key (storage_location_id, organization_id) references public.storage_locations(id, organization_id),
  foreign key (supplier_id, organization_id) references public.suppliers(id, organization_id),
  unique (id, organization_id)
);

create table if not exists public.inventory_movements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  storage_location_id uuid not null,
  food_item_id uuid not null,
  lot_id uuid,
  movement_type text not null check (movement_type in (
    'receipt','consumption','waste','transfer_in','transfer_out',
    'adjustment_in','adjustment_out','reversal'
  )),
  quantity_delta_base numeric(20,6) not null check (quantity_delta_base <> 0),
  base_unit text not null references public.units_of_measure(code) on delete restrict,
  unit_cost_snapshot numeric(20,8) check (unit_cost_snapshot >= 0),
  currency char(3),
  reason_code text,
  reason_note text,
  source_system text not null default 'manual',
  source_reference text,
  idempotency_key text not null check (length(idempotency_key) between 1 and 240),
  reverses_movement_id uuid unique references public.inventory_movements(id) on delete restrict,
  actor_id uuid references auth.users(id),
  correlation_id uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(),
  foreign key (storage_location_id, organization_id) references public.storage_locations(id, organization_id),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  foreign key (lot_id, organization_id) references public.inventory_lots(id, organization_id),
  unique (organization_id, source_system, idempotency_key),
  check ((unit_cost_snapshot is null and currency is null) or
         (unit_cost_snapshot is not null and currency is not null and currency ~ '^[A-Z]{3},
  check (
    (movement_type in ('receipt','transfer_in','adjustment_in') and quantity_delta_base > 0)
    or (movement_type in ('consumption','waste','transfer_out','adjustment_out') and quantity_delta_base < 0)
    or movement_type = 'reversal'
  )
);
create index if not exists inventory_movements_item_time
  on public.inventory_movements(organization_id, food_item_id, created_at desc);
create index if not exists inventory_movements_location_time
  on public.inventory_movements(organization_id, storage_location_id, created_at desc);
create index if not exists inventory_movements_lot
  on public.inventory_movements(lot_id) where lot_id is not null;

create table if not exists public.inventory_balances (
  organization_id uuid not null,
  storage_location_id uuid not null,
  food_item_id uuid not null,
  lot_id uuid,
  quantity_on_hand_base numeric(20,6) not null default 0,
  updated_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  unique nulls not distinct (storage_location_id, food_item_id, lot_id),
  foreign key (storage_location_id, organization_id) references public.storage_locations(id, organization_id),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  foreign key (lot_id, organization_id) references public.inventory_lots(id, organization_id)
);
create index if not exists inventory_balances_org_item
  on public.inventory_balances(organization_id, food_item_id, storage_location_id);

-- ---------- Authorization helpers ----------
create or replace function public.inventory_can_access_location(
  p_location_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.storage_locations l
    join public.inventory_memberships m
      on m.organization_id = l.organization_id
     and m.user_id = auth.uid()
     and (m.property_id is null or m.property_id = l.property_id)
     and (m.outlet_id is null or m.outlet_id = l.outlet_id)
    where l.id = p_location_id
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

create or replace function public.inventory_can_access_property(p_property_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.properties p
    join public.inventory_memberships m on m.organization_id = p.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = p.id)
    where p.id = p_property_id
  );
$$;

create or replace function public.inventory_can_access_outlet(p_outlet_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.outlets o
    join public.inventory_memberships m on m.organization_id = o.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = o.property_id)
      and (m.outlet_id is null or m.outlet_id = o.id)
    where o.id = p_outlet_id
  );
$$;

create or replace function public.inventory_can_access_org(
  p_organization_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.inventory_memberships m
    where m.organization_id = p_organization_id
      and m.user_id = auth.uid()
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

revoke all on function public.inventory_can_access_location(uuid,text[]) from public, anon;
revoke all on function public.inventory_can_access_property(uuid) from public, anon;
revoke all on function public.inventory_can_access_outlet(uuid) from public, anon;
revoke all on function public.inventory_can_access_org(uuid,text[]) from public, anon;
grant execute on function public.inventory_can_access_location(uuid,text[]) to authenticated;
grant execute on function public.inventory_can_access_property(uuid) to authenticated;
grant execute on function public.inventory_can_access_outlet(uuid) to authenticated;
grant execute on function public.inventory_can_access_org(uuid,text[]) to authenticated;

-- ---------- RLS ----------
alter table public.organizations enable row level security;
alter table public.brands enable row level security;
alter table public.properties enable row level security;
alter table public.outlets enable row level security;
alter table public.storage_locations enable row level security;
alter table public.inventory_memberships enable row level security;
alter table public.units_of_measure enable row level security;
alter table public.unit_conversions enable row level security;
alter table public.suppliers enable row level security;
alter table public.food_items enable row level security;
alter table public.supplier_catalogue_items enable row level security;
alter table public.inventory_lots enable row level security;
alter table public.inventory_movements enable row level security;
alter table public.inventory_balances enable row level security;

create policy org_read on public.organizations for select to authenticated
  using (public.inventory_can_access_org(id));
create policy brands_read on public.brands for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy properties_read on public.properties for select to authenticated
  using (public.inventory_can_access_property(id));
create policy outlets_read on public.outlets for select to authenticated
  using (public.inventory_can_access_outlet(id));
create policy locations_read on public.storage_locations for select to authenticated
  using (public.inventory_can_access_location(id));
create policy memberships_read_self_or_admin on public.inventory_memberships for select to authenticated
  using (user_id = auth.uid() or public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy units_read on public.units_of_measure for select to authenticated using (active);
create policy conversions_read on public.unit_conversions for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy conversions_admin_insert on public.unit_conversions for insert to authenticated
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy suppliers_read on public.suppliers for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy suppliers_admin_write on public.suppliers for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy food_items_read on public.food_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy food_items_write on public.food_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]));

create policy supplier_catalogue_read on public.supplier_catalogue_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy supplier_catalogue_write on public.supplier_catalogue_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy lots_read on public.inventory_lots for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy lots_write on public.inventory_lots for all to authenticated
  using (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]))
  with check (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]));

create policy movements_read on public.inventory_movements for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy balances_read on public.inventory_balances for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));

-- No direct INSERT/UPDATE/DELETE grants on ledger or balance tables.
revoke all on public.inventory_movements, public.inventory_balances from anon, authenticated;
grant select on public.inventory_movements, public.inventory_balances to authenticated;

-- ---------- Ledger invariants ----------
create or replace function public.inventory_reject_ledger_mutation()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'Inventory ledger is append-only. Reverse or correct with a new movement.';
end;
$$;

drop trigger if exists inventory_movements_immutable on public.inventory_movements;
create trigger inventory_movements_immutable
before update or delete on public.inventory_movements
for each row execute function public.inventory_reject_ledger_mutation();

create or replace function public.inventory_apply_balance_projection()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.inventory_balances(
    organization_id, storage_location_id, food_item_id, lot_id, quantity_on_hand_base, updated_at
  ) values (
    new.organization_id, new.storage_location_id, new.food_item_id, new.lot_id,
    new.quantity_delta_base, now()
  )
  on conflict (storage_location_id, food_item_id, lot_id)
  do update set
    quantity_on_hand_base = public.inventory_balances.quantity_on_hand_base + excluded.quantity_on_hand_base,
    updated_at = now();

  if exists (
    select 1 from public.inventory_balances b
    where b.storage_location_id = new.storage_location_id
      and b.food_item_id = new.food_item_id
      and b.lot_id is not distinct from new.lot_id
      and b.quantity_on_hand_base < 0
  ) then
    raise exception 'Insufficient stock: movement would make on-hand quantity negative';
  end if;
  return new;
end;
$$;

drop trigger if exists inventory_movements_project_balance on public.inventory_movements;
create trigger inventory_movements_project_balance
after insert on public.inventory_movements
for each row execute function public.inventory_apply_balance_projection();

-- ---------- Conversion resolver ----------
create or replace function public.inventory_conversion_factor(
  p_organization_id uuid, p_from_unit text, p_to_unit text
) returns numeric
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_factor numeric(24,12);
  v_from_dimension text;
  v_to_dimension text;
begin
  if not public.inventory_can_access_org(p_organization_id) then
    raise exception 'Organization access required for unit conversion';
  end if;
  if p_from_unit = p_to_unit then return 1; end if;
  select dimension into v_from_dimension from public.units_of_measure where code = p_from_unit and active;
  select dimension into v_to_dimension from public.units_of_measure where code = p_to_unit and active;
  if v_from_dimension is null or v_to_dimension is null or v_from_dimension <> v_to_dimension then
    raise exception 'Units are unknown, inactive, or dimensionally incompatible';
  end if;

  select factor into v_factor
  from public.unit_conversions
  where organization_id = p_organization_id
    and from_unit = p_from_unit and to_unit = p_to_unit
    and approved = true and effective_from <= now()
  order by effective_from desc limit 1;

  if v_factor is null then
    select 1 / factor into v_factor
    from public.unit_conversions
    where organization_id = p_organization_id
      and from_unit = p_to_unit and to_unit = p_from_unit
      and approved = true and effective_from <= now()
    order by effective_from desc limit 1;
  end if;
  if v_factor is null then
    raise exception 'No approved conversion exists from % to % for this organization', p_from_unit, p_to_unit;
  end if;
  return v_factor;
end;
$$;
revoke all on function public.inventory_conversion_factor(uuid,text,text) from public, anon;
grant execute on function public.inventory_conversion_factor(uuid,text,text) to authenticated;

-- ---------- Controlled movement RPC ----------
create or replace function public.record_inventory_movement(
  p_storage_location_id uuid,
  p_food_item_id uuid,
  p_movement_type text,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_source_system text default 'manual',
  p_source_reference text default null,
  p_lot_id uuid default null,
  p_unit_cost_snapshot numeric default null,
  p_currency text default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver','kitchen_staff'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 240 then raise exception 'A valid idempotency key is required'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if p_movement_type not in ('receipt','consumption','waste','adjustment_in','adjustment_out') then
    raise exception 'Movement type is not permitted through this endpoint';
  end if;
  if not public.inventory_can_access_location(p_storage_location_id, v_roles) then
    raise exception 'Insufficient role or location access';
  end if;

  select l.organization_id, i.base_unit
    into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_storage_location_id and l.active and i.active;
  if v_org is null then raise exception 'Active food item/location pair not found in this organization'; end if;

  if p_lot_id is not null and not exists (
    select 1 from public.inventory_lots lot
    where lot.id = p_lot_id and lot.organization_id = v_org
      and lot.food_item_id = p_food_item_id and lot.storage_location_id = p_storage_location_id
  ) then raise exception 'Lot does not belong to this item and storage location'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;
  if p_movement_type in ('consumption','waste','adjustment_out') then v_delta := -v_delta; end if;
  if p_unit_cost_snapshot is not null and (p_unit_cost_snapshot < 0 or p_currency is null or p_currency !~ '^[A-Z]{3}
    raise exception 'Cost snapshots require a non-negative cost and ISO currency code';
  end if;

  insert into public.inventory_movements(
    organization_id, storage_location_id, food_item_id, lot_id, movement_type,
    quantity_delta_base, base_unit, unit_cost_snapshot, currency, reason_code,
    reason_note, source_system, source_reference, idempotency_key, actor_id
  ) values (
    v_org, p_storage_location_id, p_food_item_id, p_lot_id, p_movement_type,
    v_delta, v_base_unit, p_unit_cost_snapshot, upper(p_currency), p_reason_code,
    p_reason_note, p_source_system, p_source_reference, p_idempotency_key, auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing from public.inventory_movements
    where organization_id = v_org and source_system = p_source_system
      and idempotency_key = p_idempotency_key;
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_storage_location_id
       or v_existing.movement_type <> p_movement_type
       or v_existing.quantity_delta_base <> v_delta
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.unit_cost_snapshot is distinct from p_unit_cost_snapshot
       or v_existing.currency is distinct from upper(p_currency)
       or v_existing.reason_code is distinct from p_reason_code then
      raise exception 'Idempotency key collision: existing event payload differs';
    end if;
    return v_existing.id;
  end if;
  return v_id;
end;
$$;

-- Transfer writes both legs in one transaction. Replays return the original
-- outbound movement and do not duplicate either side.
create or replace function public.transfer_inventory_stock(
  p_from_location_id uuid,
  p_to_location_id uuid,
  p_food_item_id uuid,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_source_system text default 'manual',
  p_reason_note text default null,
  p_lot_id uuid default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_out_id uuid;
  v_in_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_source_lot public.inventory_lots%rowtype;
  v_destination_lot_id uuid;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_from_location_id = p_to_location_id then raise exception 'Transfer locations must differ'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 236 then raise exception 'Transfer idempotency key must be 1 to 236 characters'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if not public.inventory_can_access_location(p_from_location_id, v_roles)
     or not public.inventory_can_access_location(p_to_location_id, v_roles) then
    raise exception 'Transfer requires permission at both locations';
  end if;

  select l.organization_id, i.base_unit into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_from_location_id and i.active and l.active;
  if v_org is null or not exists (
    select 1 from public.storage_locations l
    where l.id = p_to_location_id and l.organization_id = v_org and l.active
  ) then raise exception 'Item and both locations must belong to the same organization'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;

  select * into v_existing from public.inventory_movements
  where organization_id = v_org and source_system = p_source_system
    and idempotency_key = p_idempotency_key || ':out';
  if found then
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_from_location_id
       or v_existing.source_reference <> p_to_location_id::text
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.quantity_delta_base <> -v_delta then
      raise exception 'Transfer idempotency key collision';
    end if;
    return v_existing.id;
  end if;

  if p_lot_id is not null then
    select * into v_source_lot from public.inventory_lots
    where id = p_lot_id and organization_id = v_org and food_item_id = p_food_item_id
      and storage_location_id = p_from_location_id;
    if not found then raise exception 'Transfer lot must exist at the source location'; end if;
    insert into public.inventory_lots(
      organization_id,food_item_id,storage_location_id,supplier_id,supplier_lot_code,
      received_at,expires_on,status
    ) values (
      v_org,p_food_item_id,p_to_location_id,v_source_lot.supplier_id,
      v_source_lot.supplier_lot_code,v_source_lot.received_at,v_source_lot.expires_on,v_source_lot.status
    ) returning id into v_destination_lot_id;
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_from_location_id,p_food_item_id,p_lot_id,'transfer_out',
    -v_delta,v_base_unit,p_source_system,p_to_location_id::text,p_idempotency_key || ':out',p_reason_note,auth.uid()
  ) returning id into v_out_id;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_to_location_id,p_food_item_id,v_destination_lot_id,'transfer_in',
    v_delta,v_base_unit,p_source_system,p_from_location_id::text,p_idempotency_key || ':in',p_reason_note,auth.uid()
  ) returning id into v_in_id;
  return v_out_id;
end;
$$;

create or replace function public.reverse_inventory_movement(
  p_movement_id uuid,
  p_idempotency_key text,
  p_reason_note text
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_original public.inventory_movements%rowtype;
  v_new_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_original from public.inventory_movements where id = p_movement_id;
  if not found then raise exception 'Original movement not found'; end if;
  if not public.inventory_can_access_location(v_original.storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]) then
    raise exception 'Manager permission required to reverse a movement';
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,unit_cost_snapshot,currency,reason_code,
    reason_note,source_system,source_reference,idempotency_key,reverses_movement_id,actor_id
  ) values (
    v_original.organization_id,v_original.storage_location_id,v_original.food_item_id,v_original.lot_id,
    'reversal',-v_original.quantity_delta_base,v_original.base_unit,v_original.unit_cost_snapshot,
    v_original.currency,'correction',p_reason_note,'reversal',p_movement_id::text,p_idempotency_key,
    p_movement_id,auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_new_id;
  if v_new_id is null then
    select id into v_new_id from public.inventory_movements
    where organization_id = v_original.organization_id and source_system = 'reversal'
      and idempotency_key = p_idempotency_key
      and reverses_movement_id = p_movement_id;
    if v_new_id is null then raise exception 'Reversal idempotency key collision'; end if;
  end if;
  return v_new_id;
end;
$$;

revoke all on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) from public, anon;
revoke all on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) from public, anon;
revoke all on function public.reverse_inventory_movement(uuid,text,text) from public, anon;
grant execute on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) to authenticated;
grant execute on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) to authenticated;
grant execute on function public.reverse_inventory_movement(uuid,text,text) to authenticated;

-- Authenticated users cannot create organizations or self-assign memberships.
revoke all on public.units_of_measure from anon, authenticated;
grant select on public.units_of_measure to authenticated;
revoke all on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships from anon, authenticated;
grant select on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships to authenticated;

commit;
)),
  check (
    (movement_type in ('receipt','transfer_in','adjustment_in') and quantity_delta_base > 0)
    or (movement_type in ('consumption','waste','transfer_out','adjustment_out') and quantity_delta_base < 0)
    or movement_type = 'reversal'
  )
);
create index if not exists inventory_movements_item_time
  on public.inventory_movements(organization_id, food_item_id, created_at desc);
create index if not exists inventory_movements_location_time
  on public.inventory_movements(organization_id, storage_location_id, created_at desc);
create index if not exists inventory_movements_lot
  on public.inventory_movements(lot_id) where lot_id is not null;

create table if not exists public.inventory_balances (
  organization_id uuid not null,
  storage_location_id uuid not null,
  food_item_id uuid not null,
  lot_id uuid,
  quantity_on_hand_base numeric(20,6) not null default 0,
  updated_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  unique nulls not distinct (storage_location_id, food_item_id, lot_id),
  foreign key (storage_location_id, organization_id) references public.storage_locations(id, organization_id),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  foreign key (lot_id, organization_id) references public.inventory_lots(id, organization_id)
);
create index if not exists inventory_balances_org_item
  on public.inventory_balances(organization_id, food_item_id, storage_location_id);

-- ---------- Authorization helpers ----------
create or replace function public.inventory_can_access_location(
  p_location_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.storage_locations l
    join public.inventory_memberships m
      on m.organization_id = l.organization_id
     and m.user_id = auth.uid()
     and (m.property_id is null or m.property_id = l.property_id)
     and (m.outlet_id is null or m.outlet_id = l.outlet_id)
    where l.id = p_location_id
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

create or replace function public.inventory_can_access_property(p_property_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.properties p
    join public.inventory_memberships m on m.organization_id = p.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = p.id)
    where p.id = p_property_id
  );
$$;

create or replace function public.inventory_can_access_outlet(p_outlet_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.outlets o
    join public.inventory_memberships m on m.organization_id = o.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = o.property_id)
      and (m.outlet_id is null or m.outlet_id = o.id)
    where o.id = p_outlet_id
  );
$$;

create or replace function public.inventory_can_access_org(
  p_organization_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.inventory_memberships m
    where m.organization_id = p_organization_id
      and m.user_id = auth.uid()
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

revoke all on function public.inventory_can_access_location(uuid,text[]) from public, anon;
revoke all on function public.inventory_can_access_property(uuid) from public, anon;
revoke all on function public.inventory_can_access_outlet(uuid) from public, anon;
revoke all on function public.inventory_can_access_org(uuid,text[]) from public, anon;
grant execute on function public.inventory_can_access_location(uuid,text[]) to authenticated;
grant execute on function public.inventory_can_access_property(uuid) to authenticated;
grant execute on function public.inventory_can_access_outlet(uuid) to authenticated;
grant execute on function public.inventory_can_access_org(uuid,text[]) to authenticated;

-- ---------- RLS ----------
alter table public.organizations enable row level security;
alter table public.brands enable row level security;
alter table public.properties enable row level security;
alter table public.outlets enable row level security;
alter table public.storage_locations enable row level security;
alter table public.inventory_memberships enable row level security;
alter table public.units_of_measure enable row level security;
alter table public.unit_conversions enable row level security;
alter table public.suppliers enable row level security;
alter table public.food_items enable row level security;
alter table public.supplier_catalogue_items enable row level security;
alter table public.inventory_lots enable row level security;
alter table public.inventory_movements enable row level security;
alter table public.inventory_balances enable row level security;

create policy org_read on public.organizations for select to authenticated
  using (public.inventory_can_access_org(id));
create policy brands_read on public.brands for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy properties_read on public.properties for select to authenticated
  using (public.inventory_can_access_property(id));
create policy outlets_read on public.outlets for select to authenticated
  using (public.inventory_can_access_outlet(id));
create policy locations_read on public.storage_locations for select to authenticated
  using (public.inventory_can_access_location(id));
create policy memberships_read_self_or_admin on public.inventory_memberships for select to authenticated
  using (user_id = auth.uid() or public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy units_read on public.units_of_measure for select to authenticated using (active);
create policy conversions_read on public.unit_conversions for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy conversions_admin_insert on public.unit_conversions for insert to authenticated
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy suppliers_read on public.suppliers for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy suppliers_admin_write on public.suppliers for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy food_items_read on public.food_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy food_items_write on public.food_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]));

create policy supplier_catalogue_read on public.supplier_catalogue_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy supplier_catalogue_write on public.supplier_catalogue_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy lots_read on public.inventory_lots for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy lots_write on public.inventory_lots for all to authenticated
  using (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]))
  with check (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]));

create policy movements_read on public.inventory_movements for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy balances_read on public.inventory_balances for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));

-- No direct INSERT/UPDATE/DELETE grants on ledger or balance tables.
revoke all on public.inventory_movements, public.inventory_balances from anon, authenticated;
grant select on public.inventory_movements, public.inventory_balances to authenticated;

-- ---------- Ledger invariants ----------
create or replace function public.inventory_reject_ledger_mutation()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'Inventory ledger is append-only. Reverse or correct with a new movement.';
end;
$$;

drop trigger if exists inventory_movements_immutable on public.inventory_movements;
create trigger inventory_movements_immutable
before update or delete on public.inventory_movements
for each row execute function public.inventory_reject_ledger_mutation();

create or replace function public.inventory_apply_balance_projection()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.inventory_balances(
    organization_id, storage_location_id, food_item_id, lot_id, quantity_on_hand_base, updated_at
  ) values (
    new.organization_id, new.storage_location_id, new.food_item_id, new.lot_id,
    new.quantity_delta_base, now()
  )
  on conflict (storage_location_id, food_item_id, lot_id)
  do update set
    quantity_on_hand_base = public.inventory_balances.quantity_on_hand_base + excluded.quantity_on_hand_base,
    updated_at = now();

  if exists (
    select 1 from public.inventory_balances b
    where b.storage_location_id = new.storage_location_id
      and b.food_item_id = new.food_item_id
      and b.lot_id is not distinct from new.lot_id
      and b.quantity_on_hand_base < 0
  ) then
    raise exception 'Insufficient stock: movement would make on-hand quantity negative';
  end if;
  return new;
end;
$$;

drop trigger if exists inventory_movements_project_balance on public.inventory_movements;
create trigger inventory_movements_project_balance
after insert on public.inventory_movements
for each row execute function public.inventory_apply_balance_projection();

-- ---------- Conversion resolver ----------
create or replace function public.inventory_conversion_factor(
  p_organization_id uuid, p_from_unit text, p_to_unit text
) returns numeric
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_factor numeric(24,12);
  v_from_dimension text;
  v_to_dimension text;
begin
  if not public.inventory_can_access_org(p_organization_id) then
    raise exception 'Organization access required for unit conversion';
  end if;
  if p_from_unit = p_to_unit then return 1; end if;
  select dimension into v_from_dimension from public.units_of_measure where code = p_from_unit and active;
  select dimension into v_to_dimension from public.units_of_measure where code = p_to_unit and active;
  if v_from_dimension is null or v_to_dimension is null or v_from_dimension <> v_to_dimension then
    raise exception 'Units are unknown, inactive, or dimensionally incompatible';
  end if;

  select factor into v_factor
  from public.unit_conversions
  where organization_id = p_organization_id
    and from_unit = p_from_unit and to_unit = p_to_unit
    and approved = true and effective_from <= now()
  order by effective_from desc limit 1;

  if v_factor is null then
    select 1 / factor into v_factor
    from public.unit_conversions
    where organization_id = p_organization_id
      and from_unit = p_to_unit and to_unit = p_from_unit
      and approved = true and effective_from <= now()
    order by effective_from desc limit 1;
  end if;
  if v_factor is null then
    raise exception 'No approved conversion exists from % to % for this organization', p_from_unit, p_to_unit;
  end if;
  return v_factor;
end;
$$;
revoke all on function public.inventory_conversion_factor(uuid,text,text) from public, anon;
grant execute on function public.inventory_conversion_factor(uuid,text,text) to authenticated;

-- ---------- Controlled movement RPC ----------
create or replace function public.record_inventory_movement(
  p_storage_location_id uuid,
  p_food_item_id uuid,
  p_movement_type text,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_source_system text default 'manual',
  p_source_reference text default null,
  p_lot_id uuid default null,
  p_unit_cost_snapshot numeric default null,
  p_currency text default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver','kitchen_staff'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 240 then raise exception 'A valid idempotency key is required'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if p_movement_type not in ('receipt','consumption','waste','adjustment_in','adjustment_out') then
    raise exception 'Movement type is not permitted through this endpoint';
  end if;
  if not public.inventory_can_access_location(p_storage_location_id, v_roles) then
    raise exception 'Insufficient role or location access';
  end if;

  select l.organization_id, i.base_unit
    into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_storage_location_id and l.active and i.active;
  if v_org is null then raise exception 'Active food item/location pair not found in this organization'; end if;

  if p_lot_id is not null and not exists (
    select 1 from public.inventory_lots lot
    where lot.id = p_lot_id and lot.organization_id = v_org
      and lot.food_item_id = p_food_item_id and lot.storage_location_id = p_storage_location_id
  ) then raise exception 'Lot does not belong to this item and storage location'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;
  if p_movement_type in ('consumption','waste','adjustment_out') then v_delta := -v_delta; end if;
  if p_unit_cost_snapshot is not null and (p_unit_cost_snapshot < 0 or p_currency !~ '^[A-Z]{3}$') then
    raise exception 'Cost snapshots require a non-negative cost and ISO currency code';
  end if;

  insert into public.inventory_movements(
    organization_id, storage_location_id, food_item_id, lot_id, movement_type,
    quantity_delta_base, base_unit, unit_cost_snapshot, currency, reason_code,
    reason_note, source_system, source_reference, idempotency_key, actor_id
  ) values (
    v_org, p_storage_location_id, p_food_item_id, p_lot_id, p_movement_type,
    v_delta, v_base_unit, p_unit_cost_snapshot, upper(p_currency), p_reason_code,
    p_reason_note, p_source_system, p_source_reference, p_idempotency_key, auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing from public.inventory_movements
    where organization_id = v_org and source_system = p_source_system
      and idempotency_key = p_idempotency_key;
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_storage_location_id
       or v_existing.movement_type <> p_movement_type
       or v_existing.quantity_delta_base <> v_delta
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.unit_cost_snapshot is distinct from p_unit_cost_snapshot
       or v_existing.currency is distinct from upper(p_currency)
       or v_existing.reason_code is distinct from p_reason_code then
      raise exception 'Idempotency key collision: existing event payload differs';
    end if;
    return v_existing.id;
  end if;
  return v_id;
end;
$$;

-- Transfer writes both legs in one transaction. Replays return the original
-- outbound movement and do not duplicate either side.
create or replace function public.transfer_inventory_stock(
  p_from_location_id uuid,
  p_to_location_id uuid,
  p_food_item_id uuid,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_source_system text default 'manual',
  p_reason_note text default null,
  p_lot_id uuid default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_out_id uuid;
  v_in_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_source_lot public.inventory_lots%rowtype;
  v_destination_lot_id uuid;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_from_location_id = p_to_location_id then raise exception 'Transfer locations must differ'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 236 then raise exception 'Transfer idempotency key must be 1 to 236 characters'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if not public.inventory_can_access_location(p_from_location_id, v_roles)
     or not public.inventory_can_access_location(p_to_location_id, v_roles) then
    raise exception 'Transfer requires permission at both locations';
  end if;

  select l.organization_id, i.base_unit into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_from_location_id and i.active and l.active;
  if v_org is null or not exists (
    select 1 from public.storage_locations l
    where l.id = p_to_location_id and l.organization_id = v_org and l.active
  ) then raise exception 'Item and both locations must belong to the same organization'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;

  select * into v_existing from public.inventory_movements
  where organization_id = v_org and source_system = p_source_system
    and idempotency_key = p_idempotency_key || ':out';
  if found then
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_from_location_id
       or v_existing.source_reference <> p_to_location_id::text
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.quantity_delta_base <> -v_delta then
      raise exception 'Transfer idempotency key collision';
    end if;
    return v_existing.id;
  end if;

  if p_lot_id is not null then
    select * into v_source_lot from public.inventory_lots
    where id = p_lot_id and organization_id = v_org and food_item_id = p_food_item_id
      and storage_location_id = p_from_location_id;
    if not found then raise exception 'Transfer lot must exist at the source location'; end if;
    insert into public.inventory_lots(
      organization_id,food_item_id,storage_location_id,supplier_id,supplier_lot_code,
      received_at,expires_on,status
    ) values (
      v_org,p_food_item_id,p_to_location_id,v_source_lot.supplier_id,
      v_source_lot.supplier_lot_code,v_source_lot.received_at,v_source_lot.expires_on,v_source_lot.status
    ) returning id into v_destination_lot_id;
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_from_location_id,p_food_item_id,p_lot_id,'transfer_out',
    -v_delta,v_base_unit,p_source_system,p_to_location_id::text,p_idempotency_key || ':out',p_reason_note,auth.uid()
  ) returning id into v_out_id;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_to_location_id,p_food_item_id,v_destination_lot_id,'transfer_in',
    v_delta,v_base_unit,p_source_system,p_from_location_id::text,p_idempotency_key || ':in',p_reason_note,auth.uid()
  ) returning id into v_in_id;
  return v_out_id;
end;
$$;

create or replace function public.reverse_inventory_movement(
  p_movement_id uuid,
  p_idempotency_key text,
  p_reason_note text
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_original public.inventory_movements%rowtype;
  v_new_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_original from public.inventory_movements where id = p_movement_id;
  if not found then raise exception 'Original movement not found'; end if;
  if not public.inventory_can_access_location(v_original.storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]) then
    raise exception 'Manager permission required to reverse a movement';
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,unit_cost_snapshot,currency,reason_code,
    reason_note,source_system,source_reference,idempotency_key,reverses_movement_id,actor_id
  ) values (
    v_original.organization_id,v_original.storage_location_id,v_original.food_item_id,v_original.lot_id,
    'reversal',-v_original.quantity_delta_base,v_original.base_unit,v_original.unit_cost_snapshot,
    v_original.currency,'correction',p_reason_note,'reversal',p_movement_id::text,p_idempotency_key,
    p_movement_id,auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_new_id;
  if v_new_id is null then
    select id into v_new_id from public.inventory_movements
    where organization_id = v_original.organization_id and source_system = 'reversal'
      and idempotency_key = p_idempotency_key
      and reverses_movement_id = p_movement_id;
    if v_new_id is null then raise exception 'Reversal idempotency key collision'; end if;
  end if;
  return v_new_id;
end;
$$;

revoke all on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) from public, anon;
revoke all on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) from public, anon;
revoke all on function public.reverse_inventory_movement(uuid,text,text) from public, anon;
grant execute on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) to authenticated;
grant execute on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) to authenticated;
grant execute on function public.reverse_inventory_movement(uuid,text,text) to authenticated;

-- Authenticated users cannot create organizations or self-assign memberships.
revoke all on public.units_of_measure from anon, authenticated;
grant select on public.units_of_measure to authenticated;
revoke all on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships from anon, authenticated;
grant select on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships to authenticated;

commit;
) then
    raise exception 'Cost snapshots require a non-negative cost and ISO currency code';
  end if;

  insert into public.inventory_movements(
    organization_id, storage_location_id, food_item_id, lot_id, movement_type,
    quantity_delta_base, base_unit, unit_cost_snapshot, currency, reason_code,
    reason_note, source_system, source_reference, idempotency_key, actor_id
  ) values (
    v_org, p_storage_location_id, p_food_item_id, p_lot_id, p_movement_type,
    v_delta, v_base_unit, p_unit_cost_snapshot, upper(p_currency), p_reason_code,
    p_reason_note, p_source_system, p_source_reference, p_idempotency_key, auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing from public.inventory_movements
    where organization_id = v_org and source_system = p_source_system
      and idempotency_key = p_idempotency_key;
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_storage_location_id
       or v_existing.movement_type <> p_movement_type
       or v_existing.quantity_delta_base <> v_delta
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.unit_cost_snapshot is distinct from p_unit_cost_snapshot
       or v_existing.currency is distinct from upper(p_currency)
       or v_existing.reason_code is distinct from p_reason_code then
      raise exception 'Idempotency key collision: existing event payload differs';
    end if;
    return v_existing.id;
  end if;
  return v_id;
end;
$$;

-- Transfer writes both legs in one transaction. Replays return the original
-- outbound movement and do not duplicate either side.
create or replace function public.transfer_inventory_stock(
  p_from_location_id uuid,
  p_to_location_id uuid,
  p_food_item_id uuid,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_source_system text default 'manual',
  p_reason_note text default null,
  p_lot_id uuid default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_out_id uuid;
  v_in_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_source_lot public.inventory_lots%rowtype;
  v_destination_lot_id uuid;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_from_location_id = p_to_location_id then raise exception 'Transfer locations must differ'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 236 then raise exception 'Transfer idempotency key must be 1 to 236 characters'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if not public.inventory_can_access_location(p_from_location_id, v_roles)
     or not public.inventory_can_access_location(p_to_location_id, v_roles) then
    raise exception 'Transfer requires permission at both locations';
  end if;

  select l.organization_id, i.base_unit into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_from_location_id and i.active and l.active;
  if v_org is null or not exists (
    select 1 from public.storage_locations l
    where l.id = p_to_location_id and l.organization_id = v_org and l.active
  ) then raise exception 'Item and both locations must belong to the same organization'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;

  select * into v_existing from public.inventory_movements
  where organization_id = v_org and source_system = p_source_system
    and idempotency_key = p_idempotency_key || ':out';
  if found then
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_from_location_id
       or v_existing.source_reference <> p_to_location_id::text
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.quantity_delta_base <> -v_delta then
      raise exception 'Transfer idempotency key collision';
    end if;
    return v_existing.id;
  end if;

  if p_lot_id is not null then
    select * into v_source_lot from public.inventory_lots
    where id = p_lot_id and organization_id = v_org and food_item_id = p_food_item_id
      and storage_location_id = p_from_location_id;
    if not found then raise exception 'Transfer lot must exist at the source location'; end if;
    insert into public.inventory_lots(
      organization_id,food_item_id,storage_location_id,supplier_id,supplier_lot_code,
      received_at,expires_on,status
    ) values (
      v_org,p_food_item_id,p_to_location_id,v_source_lot.supplier_id,
      v_source_lot.supplier_lot_code,v_source_lot.received_at,v_source_lot.expires_on,v_source_lot.status
    ) returning id into v_destination_lot_id;
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_from_location_id,p_food_item_id,p_lot_id,'transfer_out',
    -v_delta,v_base_unit,p_source_system,p_to_location_id::text,p_idempotency_key || ':out',p_reason_note,auth.uid()
  ) returning id into v_out_id;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_to_location_id,p_food_item_id,v_destination_lot_id,'transfer_in',
    v_delta,v_base_unit,p_source_system,p_from_location_id::text,p_idempotency_key || ':in',p_reason_note,auth.uid()
  ) returning id into v_in_id;
  return v_out_id;
end;
$$;

create or replace function public.reverse_inventory_movement(
  p_movement_id uuid,
  p_idempotency_key text,
  p_reason_note text
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_original public.inventory_movements%rowtype;
  v_new_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_original from public.inventory_movements where id = p_movement_id;
  if not found then raise exception 'Original movement not found'; end if;
  if not public.inventory_can_access_location(v_original.storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]) then
    raise exception 'Manager permission required to reverse a movement';
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,unit_cost_snapshot,currency,reason_code,
    reason_note,source_system,source_reference,idempotency_key,reverses_movement_id,actor_id
  ) values (
    v_original.organization_id,v_original.storage_location_id,v_original.food_item_id,v_original.lot_id,
    'reversal',-v_original.quantity_delta_base,v_original.base_unit,v_original.unit_cost_snapshot,
    v_original.currency,'correction',p_reason_note,'reversal',p_movement_id::text,p_idempotency_key,
    p_movement_id,auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_new_id;
  if v_new_id is null then
    select id into v_new_id from public.inventory_movements
    where organization_id = v_original.organization_id and source_system = 'reversal'
      and idempotency_key = p_idempotency_key
      and reverses_movement_id = p_movement_id;
    if v_new_id is null then raise exception 'Reversal idempotency key collision'; end if;
  end if;
  return v_new_id;
end;
$$;

revoke all on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) from public, anon;
revoke all on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) from public, anon;
revoke all on function public.reverse_inventory_movement(uuid,text,text) from public, anon;
grant execute on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) to authenticated;
grant execute on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) to authenticated;
grant execute on function public.reverse_inventory_movement(uuid,text,text) to authenticated;

-- Authenticated users cannot create organizations or self-assign memberships.
revoke all on public.units_of_measure from anon, authenticated;
grant select on public.units_of_measure to authenticated;
revoke all on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships from anon, authenticated;
grant select on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships to authenticated;

commit;
)),
  check (
    (movement_type in ('receipt','transfer_in','adjustment_in') and quantity_delta_base > 0)
    or (movement_type in ('consumption','waste','transfer_out','adjustment_out') and quantity_delta_base < 0)
    or movement_type = 'reversal'
  )
);
create index if not exists inventory_movements_item_time
  on public.inventory_movements(organization_id, food_item_id, created_at desc);
create index if not exists inventory_movements_location_time
  on public.inventory_movements(organization_id, storage_location_id, created_at desc);
create index if not exists inventory_movements_lot
  on public.inventory_movements(lot_id) where lot_id is not null;

create table if not exists public.inventory_balances (
  organization_id uuid not null,
  storage_location_id uuid not null,
  food_item_id uuid not null,
  lot_id uuid,
  quantity_on_hand_base numeric(20,6) not null default 0,
  updated_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  unique nulls not distinct (storage_location_id, food_item_id, lot_id),
  foreign key (storage_location_id, organization_id) references public.storage_locations(id, organization_id),
  foreign key (food_item_id, organization_id) references public.food_items(id, organization_id),
  foreign key (lot_id, organization_id) references public.inventory_lots(id, organization_id)
);
create index if not exists inventory_balances_org_item
  on public.inventory_balances(organization_id, food_item_id, storage_location_id);

-- ---------- Authorization helpers ----------
create or replace function public.inventory_can_access_location(
  p_location_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.storage_locations l
    join public.inventory_memberships m
      on m.organization_id = l.organization_id
     and m.user_id = auth.uid()
     and (m.property_id is null or m.property_id = l.property_id)
     and (m.outlet_id is null or m.outlet_id = l.outlet_id)
    where l.id = p_location_id
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

create or replace function public.inventory_can_access_property(p_property_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.properties p
    join public.inventory_memberships m on m.organization_id = p.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = p.id)
    where p.id = p_property_id
  );
$$;

create or replace function public.inventory_can_access_outlet(p_outlet_id uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.outlets o
    join public.inventory_memberships m on m.organization_id = o.organization_id
      and m.user_id = auth.uid()
      and (m.property_id is null or m.property_id = o.property_id)
      and (m.outlet_id is null or m.outlet_id = o.id)
    where o.id = p_outlet_id
  );
$$;

create or replace function public.inventory_can_access_org(
  p_organization_id uuid,
  p_allowed_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.inventory_memberships m
    where m.organization_id = p_organization_id
      and m.user_id = auth.uid()
      and (p_allowed_roles is null or m.role = any(p_allowed_roles))
  );
$$;

revoke all on function public.inventory_can_access_location(uuid,text[]) from public, anon;
revoke all on function public.inventory_can_access_property(uuid) from public, anon;
revoke all on function public.inventory_can_access_outlet(uuid) from public, anon;
revoke all on function public.inventory_can_access_org(uuid,text[]) from public, anon;
grant execute on function public.inventory_can_access_location(uuid,text[]) to authenticated;
grant execute on function public.inventory_can_access_property(uuid) to authenticated;
grant execute on function public.inventory_can_access_outlet(uuid) to authenticated;
grant execute on function public.inventory_can_access_org(uuid,text[]) to authenticated;

-- ---------- RLS ----------
alter table public.organizations enable row level security;
alter table public.brands enable row level security;
alter table public.properties enable row level security;
alter table public.outlets enable row level security;
alter table public.storage_locations enable row level security;
alter table public.inventory_memberships enable row level security;
alter table public.units_of_measure enable row level security;
alter table public.unit_conversions enable row level security;
alter table public.suppliers enable row level security;
alter table public.food_items enable row level security;
alter table public.supplier_catalogue_items enable row level security;
alter table public.inventory_lots enable row level security;
alter table public.inventory_movements enable row level security;
alter table public.inventory_balances enable row level security;

create policy org_read on public.organizations for select to authenticated
  using (public.inventory_can_access_org(id));
create policy brands_read on public.brands for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy properties_read on public.properties for select to authenticated
  using (public.inventory_can_access_property(id));
create policy outlets_read on public.outlets for select to authenticated
  using (public.inventory_can_access_outlet(id));
create policy locations_read on public.storage_locations for select to authenticated
  using (public.inventory_can_access_location(id));
create policy memberships_read_self_or_admin on public.inventory_memberships for select to authenticated
  using (user_id = auth.uid() or public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy units_read on public.units_of_measure for select to authenticated using (active);
create policy conversions_read on public.unit_conversions for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy conversions_admin_insert on public.unit_conversions for insert to authenticated
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin']::text[]));

create policy suppliers_read on public.suppliers for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy suppliers_admin_write on public.suppliers for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy food_items_read on public.food_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy food_items_write on public.food_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]));

create policy supplier_catalogue_read on public.supplier_catalogue_items for select to authenticated
  using (public.inventory_can_access_org(organization_id));
create policy supplier_catalogue_write on public.supplier_catalogue_items for all to authenticated
  using (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]))
  with check (public.inventory_can_access_org(organization_id,
    array['organization_owner','organization_admin','property_admin','fb_director','inventory_manager']::text[]));

create policy lots_read on public.inventory_lots for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy lots_write on public.inventory_lots for all to authenticated
  using (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]))
  with check (public.inventory_can_access_location(storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager','receiver']::text[]));

create policy movements_read on public.inventory_movements for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));
create policy balances_read on public.inventory_balances for select to authenticated
  using (public.inventory_can_access_location(storage_location_id));

-- No direct INSERT/UPDATE/DELETE grants on ledger or balance tables.
revoke all on public.inventory_movements, public.inventory_balances from anon, authenticated;
grant select on public.inventory_movements, public.inventory_balances to authenticated;

-- ---------- Ledger invariants ----------
create or replace function public.inventory_reject_ledger_mutation()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'Inventory ledger is append-only. Reverse or correct with a new movement.';
end;
$$;

drop trigger if exists inventory_movements_immutable on public.inventory_movements;
create trigger inventory_movements_immutable
before update or delete on public.inventory_movements
for each row execute function public.inventory_reject_ledger_mutation();

create or replace function public.inventory_apply_balance_projection()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.inventory_balances(
    organization_id, storage_location_id, food_item_id, lot_id, quantity_on_hand_base, updated_at
  ) values (
    new.organization_id, new.storage_location_id, new.food_item_id, new.lot_id,
    new.quantity_delta_base, now()
  )
  on conflict (storage_location_id, food_item_id, lot_id)
  do update set
    quantity_on_hand_base = public.inventory_balances.quantity_on_hand_base + excluded.quantity_on_hand_base,
    updated_at = now();

  if exists (
    select 1 from public.inventory_balances b
    where b.storage_location_id = new.storage_location_id
      and b.food_item_id = new.food_item_id
      and b.lot_id is not distinct from new.lot_id
      and b.quantity_on_hand_base < 0
  ) then
    raise exception 'Insufficient stock: movement would make on-hand quantity negative';
  end if;
  return new;
end;
$$;

drop trigger if exists inventory_movements_project_balance on public.inventory_movements;
create trigger inventory_movements_project_balance
after insert on public.inventory_movements
for each row execute function public.inventory_apply_balance_projection();

-- ---------- Conversion resolver ----------
create or replace function public.inventory_conversion_factor(
  p_organization_id uuid, p_from_unit text, p_to_unit text
) returns numeric
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_factor numeric(24,12);
  v_from_dimension text;
  v_to_dimension text;
begin
  if not public.inventory_can_access_org(p_organization_id) then
    raise exception 'Organization access required for unit conversion';
  end if;
  if p_from_unit = p_to_unit then return 1; end if;
  select dimension into v_from_dimension from public.units_of_measure where code = p_from_unit and active;
  select dimension into v_to_dimension from public.units_of_measure where code = p_to_unit and active;
  if v_from_dimension is null or v_to_dimension is null or v_from_dimension <> v_to_dimension then
    raise exception 'Units are unknown, inactive, or dimensionally incompatible';
  end if;

  select factor into v_factor
  from public.unit_conversions
  where organization_id = p_organization_id
    and from_unit = p_from_unit and to_unit = p_to_unit
    and approved = true and effective_from <= now()
  order by effective_from desc limit 1;

  if v_factor is null then
    select 1 / factor into v_factor
    from public.unit_conversions
    where organization_id = p_organization_id
      and from_unit = p_to_unit and to_unit = p_from_unit
      and approved = true and effective_from <= now()
    order by effective_from desc limit 1;
  end if;
  if v_factor is null then
    raise exception 'No approved conversion exists from % to % for this organization', p_from_unit, p_to_unit;
  end if;
  return v_factor;
end;
$$;
revoke all on function public.inventory_conversion_factor(uuid,text,text) from public, anon;
grant execute on function public.inventory_conversion_factor(uuid,text,text) to authenticated;

-- ---------- Controlled movement RPC ----------
create or replace function public.record_inventory_movement(
  p_storage_location_id uuid,
  p_food_item_id uuid,
  p_movement_type text,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_source_system text default 'manual',
  p_source_reference text default null,
  p_lot_id uuid default null,
  p_unit_cost_snapshot numeric default null,
  p_currency text default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver','kitchen_staff'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 240 then raise exception 'A valid idempotency key is required'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if p_movement_type not in ('receipt','consumption','waste','adjustment_in','adjustment_out') then
    raise exception 'Movement type is not permitted through this endpoint';
  end if;
  if not public.inventory_can_access_location(p_storage_location_id, v_roles) then
    raise exception 'Insufficient role or location access';
  end if;

  select l.organization_id, i.base_unit
    into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_storage_location_id and l.active and i.active;
  if v_org is null then raise exception 'Active food item/location pair not found in this organization'; end if;

  if p_lot_id is not null and not exists (
    select 1 from public.inventory_lots lot
    where lot.id = p_lot_id and lot.organization_id = v_org
      and lot.food_item_id = p_food_item_id and lot.storage_location_id = p_storage_location_id
  ) then raise exception 'Lot does not belong to this item and storage location'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;
  if p_movement_type in ('consumption','waste','adjustment_out') then v_delta := -v_delta; end if;
  if p_unit_cost_snapshot is not null and (p_unit_cost_snapshot < 0 or p_currency !~ '^[A-Z]{3}$') then
    raise exception 'Cost snapshots require a non-negative cost and ISO currency code';
  end if;

  insert into public.inventory_movements(
    organization_id, storage_location_id, food_item_id, lot_id, movement_type,
    quantity_delta_base, base_unit, unit_cost_snapshot, currency, reason_code,
    reason_note, source_system, source_reference, idempotency_key, actor_id
  ) values (
    v_org, p_storage_location_id, p_food_item_id, p_lot_id, p_movement_type,
    v_delta, v_base_unit, p_unit_cost_snapshot, upper(p_currency), p_reason_code,
    p_reason_note, p_source_system, p_source_reference, p_idempotency_key, auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing from public.inventory_movements
    where organization_id = v_org and source_system = p_source_system
      and idempotency_key = p_idempotency_key;
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_storage_location_id
       or v_existing.movement_type <> p_movement_type
       or v_existing.quantity_delta_base <> v_delta
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.unit_cost_snapshot is distinct from p_unit_cost_snapshot
       or v_existing.currency is distinct from upper(p_currency)
       or v_existing.reason_code is distinct from p_reason_code then
      raise exception 'Idempotency key collision: existing event payload differs';
    end if;
    return v_existing.id;
  end if;
  return v_id;
end;
$$;

-- Transfer writes both legs in one transaction. Replays return the original
-- outbound movement and do not duplicate either side.
create or replace function public.transfer_inventory_stock(
  p_from_location_id uuid,
  p_to_location_id uuid,
  p_food_item_id uuid,
  p_quantity numeric,
  p_input_unit text,
  p_idempotency_key text,
  p_source_system text default 'manual',
  p_reason_note text default null,
  p_lot_id uuid default null
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_org uuid;
  v_base_unit text;
  v_factor numeric;
  v_delta numeric(20,6);
  v_out_id uuid;
  v_in_id uuid;
  v_existing public.inventory_movements%rowtype;
  v_source_lot public.inventory_lots%rowtype;
  v_destination_lot_id uuid;
  v_roles text[] := array[
    'organization_owner','organization_admin','property_admin','fb_director',
    'outlet_manager','inventory_manager','receiver'
  ];
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_from_location_id = p_to_location_id then raise exception 'Transfer locations must differ'; end if;
  if p_source_system is null or length(trim(p_source_system)) = 0 then raise exception 'Source system is required'; end if;
  if length(coalesce(p_idempotency_key,'')) not between 1 and 236 then raise exception 'Transfer idempotency key must be 1 to 236 characters'; end if;
  if p_quantity is null or p_quantity <= 0 then raise exception 'Quantity must be positive'; end if;
  if not public.inventory_can_access_location(p_from_location_id, v_roles)
     or not public.inventory_can_access_location(p_to_location_id, v_roles) then
    raise exception 'Transfer requires permission at both locations';
  end if;

  select l.organization_id, i.base_unit into v_org, v_base_unit
  from public.storage_locations l
  join public.food_items i on i.id = p_food_item_id and i.organization_id = l.organization_id
  where l.id = p_from_location_id and i.active and l.active;
  if v_org is null or not exists (
    select 1 from public.storage_locations l
    where l.id = p_to_location_id and l.organization_id = v_org and l.active
  ) then raise exception 'Item and both locations must belong to the same organization'; end if;

  v_factor := public.inventory_conversion_factor(v_org, p_input_unit, v_base_unit);
  v_delta := round(p_quantity * v_factor, 6);
  if v_delta <= 0 then raise exception 'Converted quantity rounds to zero'; end if;

  select * into v_existing from public.inventory_movements
  where organization_id = v_org and source_system = p_source_system
    and idempotency_key = p_idempotency_key || ':out';
  if found then
    if v_existing.food_item_id <> p_food_item_id
       or v_existing.storage_location_id <> p_from_location_id
       or v_existing.source_reference <> p_to_location_id::text
       or v_existing.lot_id is distinct from p_lot_id
       or v_existing.quantity_delta_base <> -v_delta then
      raise exception 'Transfer idempotency key collision';
    end if;
    return v_existing.id;
  end if;

  if p_lot_id is not null then
    select * into v_source_lot from public.inventory_lots
    where id = p_lot_id and organization_id = v_org and food_item_id = p_food_item_id
      and storage_location_id = p_from_location_id;
    if not found then raise exception 'Transfer lot must exist at the source location'; end if;
    insert into public.inventory_lots(
      organization_id,food_item_id,storage_location_id,supplier_id,supplier_lot_code,
      received_at,expires_on,status
    ) values (
      v_org,p_food_item_id,p_to_location_id,v_source_lot.supplier_id,
      v_source_lot.supplier_lot_code,v_source_lot.received_at,v_source_lot.expires_on,v_source_lot.status
    ) returning id into v_destination_lot_id;
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_from_location_id,p_food_item_id,p_lot_id,'transfer_out',
    -v_delta,v_base_unit,p_source_system,p_to_location_id::text,p_idempotency_key || ':out',p_reason_note,auth.uid()
  ) returning id into v_out_id;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,source_system,source_reference,idempotency_key,reason_note,actor_id
  ) values (
    v_org,p_to_location_id,p_food_item_id,v_destination_lot_id,'transfer_in',
    v_delta,v_base_unit,p_source_system,p_from_location_id::text,p_idempotency_key || ':in',p_reason_note,auth.uid()
  ) returning id into v_in_id;
  return v_out_id;
end;
$$;

create or replace function public.reverse_inventory_movement(
  p_movement_id uuid,
  p_idempotency_key text,
  p_reason_note text
) returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_original public.inventory_movements%rowtype;
  v_new_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_original from public.inventory_movements where id = p_movement_id;
  if not found then raise exception 'Original movement not found'; end if;
  if not public.inventory_can_access_location(v_original.storage_location_id,
    array['organization_owner','organization_admin','property_admin','fb_director','outlet_manager','inventory_manager']::text[]) then
    raise exception 'Manager permission required to reverse a movement';
  end if;

  insert into public.inventory_movements(
    organization_id,storage_location_id,food_item_id,lot_id,movement_type,
    quantity_delta_base,base_unit,unit_cost_snapshot,currency,reason_code,
    reason_note,source_system,source_reference,idempotency_key,reverses_movement_id,actor_id
  ) values (
    v_original.organization_id,v_original.storage_location_id,v_original.food_item_id,v_original.lot_id,
    'reversal',-v_original.quantity_delta_base,v_original.base_unit,v_original.unit_cost_snapshot,
    v_original.currency,'correction',p_reason_note,'reversal',p_movement_id::text,p_idempotency_key,
    p_movement_id,auth.uid()
  )
  on conflict (organization_id, source_system, idempotency_key) do nothing
  returning id into v_new_id;
  if v_new_id is null then
    select id into v_new_id from public.inventory_movements
    where organization_id = v_original.organization_id and source_system = 'reversal'
      and idempotency_key = p_idempotency_key
      and reverses_movement_id = p_movement_id;
    if v_new_id is null then raise exception 'Reversal idempotency key collision'; end if;
  end if;
  return v_new_id;
end;
$$;

revoke all on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) from public, anon;
revoke all on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) from public, anon;
revoke all on function public.reverse_inventory_movement(uuid,text,text) from public, anon;
grant execute on function public.record_inventory_movement(uuid,uuid,text,numeric,text,text,text,text,text,text,uuid,numeric,text) to authenticated;
grant execute on function public.transfer_inventory_stock(uuid,uuid,uuid,numeric,text,text,text,text,uuid) to authenticated;
grant execute on function public.reverse_inventory_movement(uuid,text,text) to authenticated;

-- Authenticated users cannot create organizations or self-assign memberships.
revoke all on public.units_of_measure from anon, authenticated;
grant select on public.units_of_measure to authenticated;
revoke all on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships from anon, authenticated;
grant select on public.organizations, public.brands, public.properties, public.outlets,
  public.storage_locations, public.inventory_memberships to authenticated;

commit;
