CREATE TABLE IF NOT EXISTS telemetry_history (
    id text PRIMARY KEY,
    zone_id text NOT NULL,
    recorded_at bigint NOT NULL,
    payload jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS telemetry_history_timestamp_idx
    ON telemetry_history (recorded_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS telemetry_history_zone_timestamp_idx
    ON telemetry_history (zone_id, recorded_at DESC, id DESC);
