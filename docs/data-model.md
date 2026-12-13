# Operational data model

The operational database (PostgreSQL) has five schemas:

| Schema | Holds | Written by |
|---|---|---|
| `ref` | Master data: zones and H3 cells, hubs, lockers, services and prices, retailers, vehicles, couriers | Loaders from `config/company_profile.yaml` and `geo/derived` |
| `ops` | Operations: recipients, parcels, tours, stops, delivery attempts, returns, the parcel event log | The generator (later: the operational services) |
| `gen` | Generator plans and parameters derived from the company profile | The generator only; no grants for services or exports |
| `geo_import` | Raw open data before it is turned into reference data | Geo import tasks |
| `export` | Views read by the lake export: what may leave the database ([ADR-0010](adr/0010-lake-export-with-lambda-and-parquet.md)) | Migrations |

Migrations are in `db/migrations`; the rules the schema enforces are tested in `db/tests`, the rules the generated data must follow in `db/tests/generated`.

## Tables and relationships

```mermaid
erDiagram
    ZONE ||--|{ ZONE_H3_CELL : "made of"
    HUB ||--o{ ZONE : "home hub of"
    ZONE ||--o{ LOCKER : contains
    ZONE ||--o{ RECIPIENT : contains
    RETAILER_SEGMENT ||--o{ RETAILER : groups
    RETAILER_TIER ||--o{ RETAILER : "discount of"
    SERVICE ||--o{ SERVICE_PRICE : "priced by"
    VEHICLE_TYPE ||--o{ VEHICLE : "type of"
    HUB ||--o{ VEHICLE : "based at"
    HUB ||--o{ COURIER : "based at"

    RETAILER ||--o{ PARCEL : sends
    RECIPIENT ||--o{ PARCEL : receives
    SERVICE ||--o{ PARCEL : "booked as"
    LOCKER |o--o{ PARCEL : "target locker"
    ZONE ||--o{ TOUR : serves
    VEHICLE |o--o{ TOUR : drives
    COURIER |o--o{ TOUR : drives
    TOUR ||--|{ STOP : "visits in order"
    RECIPIENT |o--o{ STOP : "address stop"
    LOCKER |o--o{ STOP : "locker stop"
    PARCEL ||--|{ DELIVERY_ATTEMPT : "attempted"
    STOP ||--|{ DELIVERY_ATTEMPT : "at"
    PARCEL ||--o| PARCEL_RETURN : "returned as"
    PARCEL ||..o{ PARCEL_EVENT : "tracking_code, no foreign key"

    PARCEL {
        bigint parcel_id PK
        text tracking_code UK
        int retailer_id FK
        bigint recipient_id FK
        code service_code FK
        int locker_id FK
        timestamptz booked_at
        date planned_delivery_date
        timestamptz window_start
        timestamptz window_end
        text status
        timestamptz delivered_at
        timestamptz collected_at
    }
    TOUR {
        bigint tour_id PK
        date tour_date
        text wave
        smallint zone_id FK
        code vehicle_type_code FK
        text vehicle_code FK "NULL for partner vans"
        smallint courier_id FK "NULL for partner vans"
        timestamptz started_at
        timestamptz ended_at
        numeric distance_km
    }
    STOP {
        bigint stop_id PK
        bigint tour_id FK
        smallint stop_sequence
        bigint recipient_id FK
        int locker_id FK
        timestamptz planned_arrival
        timestamptz arrived_at
        timestamptz departed_at
    }
    DELIVERY_ATTEMPT {
        bigint attempt_id PK
        bigint parcel_id FK
        bigint stop_id FK
        smallint attempt_number
        timestamptz attempted_at
        text outcome
        text failure_reason
    }
    PARCEL_RETURN {
        bigint return_id PK
        bigint parcel_id FK
        code service_code FK
        timestamptz requested_at
        timestamptz collected_at
        timestamptz returned_to_retailer_at
    }
    PARCEL_EVENT {
        bigint ingest_id PK
        timestamptz ingested_at PK "partition key"
        uuid event_id "not unique"
        text tracking_code
        text event_type
        timestamptz event_time
        text source
        int device_sequence
    }
```

## Grain and key rules

| Table | One row per | Notes |
|---|---|---|
| `ops.parcel` | Parcel, current state | Status and times are updated as the parcel moves. History is in the event log. |
| `ops.tour` | Vehicle and courier in one wave on one day | Partner vans have neither; they are paid per parcel. |
| `ops.stop` | Address and window, or locker, on a tour | Several parcels can share a stop. |
| `ops.delivery_attempt` | Attempt to deliver a parcel | At most three per parcel; a failed attempt has a reason. |
| `ops.parcel_return` | Returned parcel | At most one per parcel. |
| `ops.parcel_event` | Event as received | Append-only, duplicates and late events included, monthly partitions by `ingested_at` ([ADR-0009](adr/0009-raw-event-log-deduplicated-downstream.md)). |

Recipients and couriers are pseudonymised: numeric IDs, no names, phone numbers or personal ID numbers. A recipient's exact location is needed for routing; analytics receive only the H3 cell and postal code ([privacy and access](privacy-and-access.md)).

## Parcel status

```mermaid
stateDiagram-v2
    [*] --> booked
    booked --> delivered: home delivery
    booked --> in_locker: locker delivery
    booked --> at_hub: failed attempt
    at_hub --> delivered: re-delivery
    at_hub --> in_locker: redirected to a locker
    at_hub --> returned_to_retailer: refused, damaged or third failure
    booked --> returned_to_retailer: refused or damaged
    in_locker --> collected
    in_locker --> returned_to_retailer: not collected in 7 days
    delivered --> [*]
    collected --> [*]
    returned_to_retailer --> [*]
```

A customer return does not change the parcel status; it is a row in `ops.parcel_return`. `out_for_delivery` is an allowed status for live operations; the generator records it as an event only.
