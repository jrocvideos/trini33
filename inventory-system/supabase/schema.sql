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
