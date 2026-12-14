import assert from "node:assert/strict";
import { test } from "node:test";
import { parquetReadObjects } from "hyparquet";
import { parquetType, parseTimestamp, toParquet } from "../src/parquet.ts";

test("timestamps keep milliseconds and the UTC offset", () => {
  assert.equal(parseTimestamp("2025-11-28 17:42:05.123456+00").toISOString(), "2025-11-28T17:42:05.123Z");
  assert.equal(parseTimestamp("2025-11-28 17:42:05+01").toISOString(), "2025-11-28T16:42:05.000Z");
  assert.equal(parseTimestamp("2025-11-28 17:42:05.5").toISOString(), "2025-11-28T17:42:05.500Z");
  assert.throws(() => parseTimestamp("28.11.2025"), /unexpected timestamp/);
});

test("PostgreSQL types map to Parquet types", () => {
  assert.equal(parquetType(20), "INT64");
  assert.equal(parquetType(23), "INT32");
  assert.equal(parquetType(1700), "DOUBLE");
  assert.equal(parquetType(1184), "TIMESTAMP");
  assert.equal(parquetType(1082), "STRING"); // dates stay text
  assert.equal(parquetType(25), "STRING");
});

test("a table without rows becomes a valid file with zero rows", async () => {
  const read = await parquetReadObjects({ file: toParquet([{ name: "return_id", dataTypeID: 20 }], []) });
  assert.equal(read.length, 0);
});

test("rows written to Parquet read back with the same values, nulls included", async () => {
  const fields = [
    { name: "parcel_id", dataTypeID: 20 },
    { name: "attempt_number", dataTypeID: 21 },
    { name: "distance_km", dataTypeID: 1700 },
    { name: "delivered_at", dataTypeID: 1184 },
    { name: "planned_delivery_date", dataTypeID: 1082 },
    { name: "zero_tailpipe", dataTypeID: 16 },
  ];
  const rows = [
    {
      parcel_id: "9007199254740993",
      attempt_number: 1,
      distance_km: "42.5",
      delivered_at: "2025-11-28 17:42:05.123456+00",
      planned_delivery_date: "2025-11-28",
      zero_tailpipe: true,
    },
    {
      parcel_id: "2",
      attempt_number: null,
      distance_km: null,
      delivered_at: null,
      planned_delivery_date: null,
      zero_tailpipe: null,
    },
  ];
  const read = await parquetReadObjects({ file: toParquet(fields, rows) });
  assert.equal(read.length, 2);
  // Beyond 2^53: INT64 must not lose precision.
  assert.equal(BigInt(read[0].parcel_id), 9007199254740993n);
  assert.equal(read[0].attempt_number, 1);
  assert.equal(read[0].distance_km, 42.5);
  assert.equal(new Date(read[0].delivered_at).toISOString(), "2025-11-28T17:42:05.123Z");
  assert.equal(read[0].planned_delivery_date, "2025-11-28");
  assert.equal(read[0].zero_tailpipe, true);
  for (const column of ["attempt_number", "distance_km", "delivered_at", "planned_delivery_date", "zero_tailpipe"]) {
    assert.equal(read[1][column], null, column);
  }
});
