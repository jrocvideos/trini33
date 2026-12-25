-- Kitchen Inventory standalone schema. Run in Supabase SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.inventory_locations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.inventory_members (
  location_id uuid not null references public.inventory_locations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'staff' check (role in ('owner','manager','staff','viewer')),
  primary key (location_id, user_id)
);
create table if not exists public.inventory_items (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.inventory_locations(id) on delete cascade,
  sku text,
  name text not null,
  category text not null default 'Other',
  unit text not null default 'each',
  quantity numeric(14,3) not null default 0 check (quantity >= 0),
  par_level numeric(14,3) not null default 0 check (par_level >= 0),
  unit_cost numeric(14,4) not null default 0 check (unit_cost >= 0),
  supplier text,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(location_id, sku)
);
create table if not exists public.inventory_movements (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.inventory_locations(id) on delete cascade,
  item_id uuid not null references public.inventory_items(id) on delete restrict,
  movement_type text not null check (movement_type in ('received','used','waste','adjustment')),
  quantity_delta numeric(14,3) not null check (quantity_delta <> 0),
  reason text,
  source text not null default 'manual',
  source_ref text,
  event_id text,
  actor_id uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique(location_id, event_id)
);
create index if not exists inventory_items_location_name on public.inventory_items(location_id, name);
create index if not exists inventory_movements_item_date on public.inventory_movements(item_id, created_at desc);

create or replace function public.is_inventory_member(target_location uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.inventory_members m where m.location_id = target_location and m.user_id = auth.uid()) $$;

alter table public.inventory_locations enable row level security;
alter table public.inventory_members enable row level security;
alter table public.inventory_items enable row level security;
alter table public.inventory_movements enable row level security;

drop policy if exists "members read own locations" on public.inventory_locations;
create policy "members read own locations" on public.inventory_locations for select using (public.is_inventory_member(id));
drop policy if exists "members read memberships" on public.inventory_members;
create policy "members read memberships" on public.inventory_members for select using (user_id = auth.uid() or public.is_inventory_member(location_id));
drop policy if exists "members read inventory" on public.inventory_items;
create policy "members read inventory" on public.inventory_items for select using (public.is_inventory_member(location_id));
drop policy if exists "managers insert inventory" on public.inventory_items;
create policy "managers insert inventory" on public.inventory_items for insert with check (exists (select 1 from public.inventory_members m where m.location_id = location_id and m.user_id = auth.uid() and m.role in ('owner','manager')));
drop policy if exists "managers update inventory" on public.inventory_items;
create policy "managers update inventory" on public.inventory_items for update using (exists (select 1 from public.inventory_members m where m.location_id = location_id and m.user_id = auth.uid() and m.role in ('owner','manager'))) with check (public.is_inventory_member(location_id));
drop policy if exists "members read movements" on public.inventory_movements;
create policy "members read movements" on public.inventory_movements for select using (public.is_inventory_member(location_id));
drop policy if exists "members record movements" on public.inventory_movements;
create policy "members record movements" on public.inventory_movements for insert with check (public.is_inventory_member(location_id));

-- Create a location and membership securely after the first authenticated user exists:
-- insert into public.inventory_locations(name) values ('Main Kitchen') returning id;
-- insert into public.inventory_members(location_id, user_id, role)
-- values ('LOCATION_UUID', auth.uid(), 'owner');
-- Run those statements as an authorized project administrator, replacing LOCATION_UUID.


-- Atomic stock movement RPC. The caller must be authenticated and a member
-- of the target location. A duplicate event_id is rejected by the unique key.
create or replace function public.record_inventory_movement(
  p_location_id uuid,
  p_item_id uuid,
  p_type text,
  p_delta numeric,
  p_reason text default null
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  new_movement_id uuid;
begin
  if not public.is_inventory_member(p_location_id) then
    raise exception 'Not a member of this inventory location';
  end if;
  if p_type not in ('received','used','waste','adjustment') then
    raise exception 'Invalid movement type';
  end if;
  if p_delta = 0 then raise exception 'Movement quantity cannot be zero'; end if;
  if (p_type = 'received' and p_delta < 0) or
     (p_type <> 'received' and p_delta > 0) then
    raise exception 'Movement sign does not match movement type';
  end if;

  update public.inventory_items
     set quantity = quantity + p_delta, updated_at = now()
   where id = p_item_id and location_id = p_location_id
     and quantity + p_delta >= 0;
  if not found then raise exception 'Item not found or insufficient stock'; end if;

  insert into public.inventory_movements
    (location_id,item_id,movement_type,quantity_delta,reason,source,actor_id)
  values
    (p_location_id,p_item_id,p_type,p_delta,p_reason,'manual',auth.uid())
  returning id into new_movement_id;
  return new_movement_id;
end;
$$;
