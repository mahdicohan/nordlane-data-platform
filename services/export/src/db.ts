import pg from "pg";

// Values that must not be converted to JavaScript Date objects: a Date has only
// milliseconds, and the saved export position must match the database exactly.
const AS_TEXT = new Set([1082, 1114, 1184]); // date, timestamp, timestamptz

export interface Db {
  query(
    sql: string,
    params?: unknown[],
  ): Promise<{
    fields: { name: string; dataTypeID: number }[];
    rows: Record<string, unknown>[];
  }>;
}

// Connection settings come from the standard PG* environment variables.
export async function connect(): Promise<pg.Client> {
  const client = new pg.Client({
    application_name: "nordlane-export",
    options: "-c TimeZone=UTC -c statement_timeout=600s",
    types: {
      getTypeParser: ((oid: number, format?: "text" | "binary") =>
        AS_TEXT.has(oid)
          ? (value: string) => value
          : pg.types.getTypeParser(oid, format)) as typeof pg.types.getTypeParser,
    },
  });
  await client.connect();
  return client;
}
