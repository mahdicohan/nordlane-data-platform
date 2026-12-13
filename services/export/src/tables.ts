// Tables exported to the lake, read from the views in the export schema.
// Incremental tables are read in key order from the last exported position; the first
// key is the watermark. Full tables are small and copied completely on every run.

export interface TableSpec {
  name: string;
  mode: "incremental" | "full";
  // Columns that order the rows; the last exported values are the saved position.
  keys: string[];
  // Rows changed in the last minute (EXPORT_SETTLE_SECONDS) are left for the next run,
  // so a transaction that started earlier but commits later is not skipped.
  settleColumn?: string;
}

const changed = (name: string, key: string): TableSpec => ({
  name,
  mode: "incremental",
  keys: ["updated_at", key],
  settleColumn: "updated_at",
});

const full = (name: string): TableSpec => ({ name, mode: "full", keys: [] });

// Full tables come last: an invocation that runs out of time stops in the large
// incremental tables, and the reference data is copied once, in the call that finishes.
export const TABLES: TableSpec[] = [
  { name: "recipient", mode: "incremental", keys: ["recipient_id"] },
  changed("parcel", "parcel_id"),
  changed("tour", "tour_id"),
  changed("stop", "stop_id"),
  changed("delivery_attempt", "attempt_id"),
  changed("parcel_return", "return_id"),
  {
    name: "parcel_event",
    mode: "incremental",
    keys: ["ingested_at", "ingest_id"],
    settleColumn: "ingested_at",
  },
  full("zone"),
  full("zone_h3_cell"),
  full("hub"),
  full("locker"),
  full("service"),
  full("service_price"),
  full("retailer"),
  full("retailer_segment"),
  full("retailer_tier"),
  full("vehicle_type"),
  full("vehicle"),
  full("courier"),
];
