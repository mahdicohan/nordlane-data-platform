import assert from "node:assert/strict";
import { test } from "node:test";
import type { Db } from "../src/db.ts";
import { exportBatch, runExport } from "../src/export.ts";
import type { ObjectStore } from "../src/store.ts";
import type { TableSpec } from "../src/tables.ts";

class MemoryStore implements ObjectStore {
  readonly objects = new Map<string, Uint8Array | string>();
  async get(key: string) {
    const value = this.objects.get(key);
    return typeof value === "string" ? value : undefined;
  }
  async put(key: string, body: Uint8Array | string) {
    this.objects.set(key, body);
  }
}

// Serves rows of an ordered table the way PostgreSQL would for the export query:
// rows after the given position, at most LIMIT rows.
function fakeDb(rows: { updated_at: string; parcel_id: string }[]): Db & { calls: unknown[][] } {
  const calls: unknown[][] = [];
  return {
    calls,
    async query(sql: string, params: unknown[] = []) {
      calls.push(params);
      const limit = Number(/LIMIT (\d+)/.exec(sql)?.[1] ?? rows.length);
      const after = params.length === 2
        ? rows.filter((r) => r.updated_at > String(params[0]) || (r.updated_at === params[0] && Number(r.parcel_id) > Number(params[1])))
        : rows;
      return {
        fields: [{ name: "updated_at", dataTypeID: 1184 }, { name: "parcel_id", dataTypeID: 20 }],
        rows: after.slice(0, limit),
      };
    },
  };
}

const parcel: TableSpec = { name: "parcel", mode: "incremental", keys: ["updated_at", "parcel_id"], settleColumn: "updated_at" };
const rows = [1, 2, 3, 4, 5].map((id) => ({ updated_at: "2025-11-28 10:00:00.000001+00", parcel_id: String(id) }));

test("an incremental export continues from the saved position", async () => {
  const db = fakeDb(rows);
  const store = new MemoryStore();
  const first = await exportBatch(db, store, parcel, 2);
  assert.deepEqual([first.rows, first.done], [2, false]);
  const second = await exportBatch(db, store, parcel, 2);
  assert.deepEqual(db.calls[1], ["2025-11-28 10:00:00.000001+00", "2"]);
  assert.equal(second.rows, 2);
  const third = await exportBatch(db, store, parcel, 2);
  assert.deepEqual([third.rows, third.done], [1, true]);
  const state = JSON.parse(String(await store.get("_state/parcel.json")));
  assert.deepEqual([state.position, state.exportedRows], [["2025-11-28 10:00:00.000001+00", "5"], 5]);
});

test("exporting the same rows again writes the same file", async () => {
  const store = new MemoryStore();
  const first = await exportBatch(fakeDb(rows), store, parcel, 2);
  store.objects.delete("_state/parcel.json"); // as if the run stopped before saving the state
  const again = await exportBatch(fakeDb(rows), store, parcel, 2);
  assert.equal(again.file, first.file);
  assert.equal(first.file, "raw/parcel/parcel-2025112810000000000100-2.parquet");
});

test("a run stops when its time budget is used up and reports it", async () => {
  let left = 3;
  const result = await runExport(fakeDb(rows), new MemoryStore(), [parcel], 1, () => left--, 1);
  assert.equal(result.done, false);
  assert.equal(result.batches.length, 3);
});

test("full tables are written as one file", async () => {
  const store = new MemoryStore();
  const batch = await exportBatch(fakeDb(rows), store, { name: "hub", mode: "full", keys: [] }, 2);
  assert.deepEqual([batch.file, batch.rows, batch.done], ["raw/hub/hub.parquet", 5, true]);
});
