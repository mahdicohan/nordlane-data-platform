import { parquetWriteBuffer } from "hyparquet-writer";

// PostgreSQL type OIDs that need a specific Parquet type. Everything else (text,
// dates, H3 cells) is written as a string. Dates stay text because the warehouse
// staging models cast them; this keeps the file format simple and lossless.
const BOOL = 16;
const INT8 = 20;
const INT2 = 21;
const INT4 = 23;
const FLOAT4 = 700;
const FLOAT8 = 701;
const NUMERIC = 1700;
const TIMESTAMP = 1114;
const TIMESTAMPTZ = 1184;

export interface Field {
  name: string;
  dataTypeID: number;
}

type ParquetType = "BOOLEAN" | "INT32" | "INT64" | "DOUBLE" | "TIMESTAMP" | "STRING";

export function parquetType(oid: number): ParquetType {
  switch (oid) {
    case BOOL:
      return "BOOLEAN";
    case INT2:
    case INT4:
      return "INT32";
    case INT8:
      return "INT64";
    case FLOAT4:
    case FLOAT8:
    case NUMERIC:
      return "DOUBLE";
    case TIMESTAMP:
    case TIMESTAMPTZ:
      return "TIMESTAMP";
    default:
      return "STRING";
  }
}

// Timestamps are read as text (see db.ts), in UTC, with up to microseconds:
// "2025-11-28 17:42:05.123456+00". Parquet gets milliseconds.
export function parseTimestamp(text: string): Date {
  const m = /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})(\.\d+)?([+-]\d{2})?(?::?(\d{2}))?$/.exec(text);
  if (!m) throw new Error(`unexpected timestamp format: ${text}`);
  const millis = (m[3] ?? ".000").padEnd(4, "0").slice(0, 4);
  const offset = m[4] === undefined ? "Z" : `${m[4]}:${m[5] ?? "00"}`;
  return new Date(`${m[1]}T${m[2]}${millis}${offset}`);
}

function convert(type: ParquetType, value: unknown): unknown {
  if (value === null || value === undefined) return null;
  switch (type) {
    case "INT64":
      return BigInt(value as string | number);
    case "INT32":
    case "DOUBLE":
      return Number(value);
    case "TIMESTAMP":
      return parseTimestamp(String(value));
    case "BOOLEAN":
      return value;
    case "STRING":
      return String(value);
  }
}

export function toParquet(fields: Field[], rows: Record<string, unknown>[]): ArrayBuffer {
  return parquetWriteBuffer({
    columnData: fields.map((field) => {
      const type = parquetType(field.dataTypeID);
      return { name: field.name, type, data: rows.map((row) => convert(type, row[field.name])) };
    }),
  });
}
