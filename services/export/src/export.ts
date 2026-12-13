import type { Db } from "./db.ts";
import { toParquet } from "./parquet.ts";
import type { ObjectStore } from "./store.ts";
import type { TableSpec } from "./tables.ts";

export interface ExportState {
  // Key values of the last exported row; null before the first export.
  position: string[] | null;
  exportedRows: number;
  lastFile: string | null;
  updatedAt: string;
}

export interface BatchResult {
  table: string;
  rows: number;
  file: string | null;
  done: boolean;
}

const stateKey = (table: string) => `_state/${table}.json`;

// The file name is derived from the last row's position, so exporting the same rows
// again (after a failed run, before the state was saved) overwrites the same file.
const slug = (values: string[]) => values.map((v) => v.replace(/[^0-9A-Za-z]/g, "")).join("-");

export async function exportBatch(
  db: Db,
  store: ObjectStore,
  spec: TableSpec,
  batchSize: number,
  settleSeconds = 60,
): Promise<BatchResult> {
  if (!Number.isInteger(settleSeconds) || settleSeconds < 0) {
    throw new Error(`settle time must be a whole number of seconds, got ${settleSeconds}`);
  }
  if (spec.mode === "full") {
    const result = await db.query(`SELECT * FROM export.${spec.name} ORDER BY 1`);
    const file = `raw/${spec.name}/${spec.name}.parquet`;
    await store.put(file, new Uint8Array(toParquet(result.fields, result.rows)));
    return { table: spec.name, rows: result.rows.length, file, done: true };
  }

  const saved = await store.get(stateKey(spec.name));
  const state: ExportState | null = saved ? JSON.parse(saved) : null;
  const keys = spec.keys.join(", ");
  const conditions: string[] = [];
  const params: unknown[] = [];
  if (state?.position) {
    params.push(...state.position);
    conditions.push(`(${keys}) > (${state.position.map((_, i) => `$${i + 1}`).join(", ")})`);
  }
  if (spec.settleColumn) conditions.push(`${spec.settleColumn} < now() - interval '${settleSeconds} seconds'`);
  const where = conditions.length > 0 ? `WHERE ${conditions.join(" AND ")}` : "";
  const result = await db.query(
    `SELECT * FROM export.${spec.name} ${where} ORDER BY ${keys} LIMIT ${batchSize}`,
    params,
  );
  if (result.rows.length === 0) {
    // A table that has never had rows still gets a file with its columns, so readers
    // of the lake find every table (an empty table, not a missing one).
    if (!state) {
      const file = `raw/${spec.name}/${spec.name}-empty.parquet`;
      await store.put(file, new Uint8Array(toParquet(result.fields, [])));
      return { table: spec.name, rows: 0, file, done: true };
    }
    return { table: spec.name, rows: 0, file: null, done: true };
  }

  const last = result.rows[result.rows.length - 1];
  const position = spec.keys.map((key) => String(last[key]));
  const file = `raw/${spec.name}/${spec.name}-${slug(position)}.parquet`;
  // The file first, then the state: if the run stops in between, the next run
  // exports the same rows again into the same file.
  await store.put(file, new Uint8Array(toParquet(result.fields, result.rows)));
  const next: ExportState = {
    position,
    exportedRows: (state?.exportedRows ?? 0) + result.rows.length,
    lastFile: file,
    updatedAt: new Date().toISOString(),
  };
  await store.put(stateKey(spec.name), `${JSON.stringify(next, null, 2)}\n`);
  return { table: spec.name, rows: result.rows.length, file, done: result.rows.length < batchSize };
}

export interface RunResult {
  done: boolean;
  batches: BatchResult[];
}

// Exports the tables in order until all are done or the time budget is used up;
// the caller then starts another run, which continues from the saved positions.
export async function runExport(
  db: Db,
  store: ObjectStore,
  tables: TableSpec[],
  batchSize: number,
  timeLeftMs: () => number,
  reserveMs: number,
  settleSeconds = 60,
): Promise<RunResult> {
  const batches: BatchResult[] = [];
  for (const spec of tables) {
    for (;;) {
      if (timeLeftMs() < reserveMs) return { done: false, batches };
      const batch = await exportBatch(db, store, spec, batchSize, settleSeconds);
      batches.push(batch);
      if (batch.done) break;
    }
  }
  return { done: true, batches };
}
