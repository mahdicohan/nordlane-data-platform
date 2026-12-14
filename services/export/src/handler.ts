import { connect } from "./db.ts";
import { runExport } from "./export.ts";
import { S3Store } from "./store.ts";
import { TABLES } from "./tables.ts";

interface ExportEvent {
  tables?: string[];
}

interface LambdaContext {
  getRemainingTimeInMillis(): number;
}

const BATCH_SIZE = Number(process.env.EXPORT_BATCH_SIZE ?? 250_000);
// Rows changed within this many seconds wait for the next run (see tables.ts).
const SETTLE_SECONDS = Number(process.env.EXPORT_SETTLE_SECONDS ?? 60);
// Time kept back for the last batch to finish before Lambda stops the function.
const RESERVE_MS = 120_000;

// Exports changed rows to s3://$LAKE_BUCKET. Returns done: false when it stopped
// because of the time limit; calling it again continues where it stopped.
export async function handler(event: ExportEvent = {}, context: LambdaContext) {
  const bucket = process.env.LAKE_BUCKET;
  if (!bucket) throw new Error("LAKE_BUCKET is not set");
  const tables = event.tables ? TABLES.filter((t) => event.tables?.includes(t.name)) : TABLES;
  const db = await connect();
  try {
    return await runExport(
      db,
      new S3Store(bucket),
      tables,
      BATCH_SIZE,
      () => context.getRemainingTimeInMillis(),
      RESERVE_MS,
      SETTLE_SECONDS,
    );
  } finally {
    await db.end();
  }
}
