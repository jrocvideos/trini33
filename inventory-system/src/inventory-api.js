import { supabase } from "./supabase.js";

/**
 * Typed-by-contract client wrappers for the Inventory Engine RPC boundary.
 * All stock writes go through PostgreSQL functions. Never mutate balances
 * or insert inventory_movements directly from the browser.
 */

function requireClient() {
  if (!supabase) throw new Error("Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY.");
  return supabase;
}

async function rpc(name, args) {
  const client = requireClient();
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(error.message);
  return data;
}

export async function listFoodItems({ organizationId, search = "" }) {
  const client = requireClient();
  let query = client
    .from("food_items")
    .select("id, sku, barcode, name, category, base_unit, active, track_lot, track_expiry, default_supplier_id")
    .eq("organization_id", organizationId)
    .eq("active", true)
    .order("name");
  if (search.trim()) query = query.ilike("name", `%${search.trim()}%`);
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return data ?? [];
}

export async function createFoodItem(input) {
  const client = requireClient();
  const { data, error } = await client.from("food_items").insert({
    organization_id: input.organizationId,
    sku: input.sku || null,
    barcode: input.barcode || null,
    name: input.name.trim(),
    category: input.category,
    base_unit: input.baseUnit,
    default_supplier_id: input.defaultSupplierId || null,
    track_lot: Boolean(input.trackLot),
    track_expiry: Boolean(input.trackExpiry)
  }).select().single();
  if (error) throw new Error(error.message);
  return data;
}

export async function listUnits() {
  const client = requireClient();
  const { data, error } = await client.from("units_of_measure")
    .select("code, display_name, dimension, precision_scale")
    .eq("active", true).order("dimension").order("display_name");
  if (error) throw new Error(error.message);
  return data ?? [];
}

export async function recordMovement(input) {
  return rpc("record_inventory_movement", {
    p_storage_location_id: input.storageLocationId,
    p_food_item_id: input.foodItemId,
    p_movement_type: input.movementType,
    p_quantity: input.quantity,
    p_input_unit: input.inputUnit,
    p_idempotency_key: input.idempotencyKey,
    p_reason_code: input.reasonCode ?? null,
    p_reason_note: input.reasonNote ?? null,
    p_source_system: input.sourceSystem ?? "manual",
    p_source_reference: input.sourceReference ?? null,
    p_lot_id: input.lotId ?? null,
    p_unit_cost_snapshot: input.unitCostSnapshot ?? null,
    p_currency: input.currency ?? null
  });
}

export async function transferStock(input) {
  return rpc("transfer_inventory_stock", {
    p_from_location_id: input.fromLocationId,
    p_to_location_id: input.toLocationId,
    p_food_item_id: input.foodItemId,
    p_quantity: input.quantity,
    p_input_unit: input.inputUnit,
    p_idempotency_key: input.idempotencyKey,
    p_source_system: input.sourceSystem ?? "manual",
    p_reason_note: input.reasonNote ?? null,
    p_lot_id: input.lotId ?? null
  });
}

export async function reverseMovement({ movementId, idempotencyKey, reasonNote }) {
  return rpc("reverse_inventory_movement", {
    p_movement_id: movementId,
    p_idempotency_key: idempotencyKey,
    p_reason_note: reasonNote
  });
}

export async function listBalances({ organizationId, storageLocationId }) {
  const client = requireClient();
  let query = client.from("inventory_balances")
    .select("storage_location_id, food_item_id, lot_id, quantity_on_hand_base, updated_at, food_items(name, sku, base_unit)")
    .eq("organization_id", organizationId)
    .order("updated_at", { ascending: false });
  if (storageLocationId) query = query.eq("storage_location_id", storageLocationId);
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return data ?? [];
}

export async function listMovementHistory({ organizationId, foodItemId, limit = 100 }) {
  const client = requireClient();
  let query = client.from("inventory_movements")
    .select("id, storage_location_id, food_item_id, lot_id, movement_type, quantity_delta_base, base_unit, unit_cost_snapshot, currency, reason_code, reason_note, source_system, source_reference, idempotency_key, actor_id, created_at")
    .eq("organization_id", organizationId)
    .order("created_at", { ascending: false })
    .limit(Math.min(Math.max(limit, 1), 500));
  if (foodItemId) query = query.eq("food_item_id", foodItemId);
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return data ?? [];
}
