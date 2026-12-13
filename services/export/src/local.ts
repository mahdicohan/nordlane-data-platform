// Runs the export without AWS, writing to a local folder (LAKE_BACKEND=local), with
// the same code as the Lambda function.
import { connect } from "./db.ts";
import { runExport } from "./export.ts";
import { FileStore } from "./store.ts";
import { TABLES } from "./tables.ts";

const root = process.env.LAKE_DIR ?? "/lake";
const batchSize = Number(process.env.EXPORT_BATCH_SIZE ?? 250_000);
// 0 when nothing else writes to the database, as in CI right after the data is generated.
const settleSeconds = Number(process.env.EXPORT_SETTLE_SECONDS ?? 60);

const db = await connect();
try {
  const result = await runExport(db, new FileStore(root), TABLES, batchSize, () => Infinity, 0, settleSeconds);
  for (const batch of result.batches) {
    if (batch.rows > 0) console.log(`${batch.table.padEnd(18)} ${String(batch.rows).padStart(8)}  ${batch.file}`);
  }
  console.log(`exported ${result.batches.reduce((n, b) => n + b.rows, 0)} rows to ${root}`);
} finally {
  await db.end();
}
