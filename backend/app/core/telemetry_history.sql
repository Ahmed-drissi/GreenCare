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

CREATE TABLE IF NOT EXISTS active_anomalies (
    id text PRIMARY KEY,
    zone_id text NOT NULL,
    recorded_at bigint NOT NULL,
    payload jsonb NOT NULL
);

CREATE TABLE IF NOT EXISTS anomaly_logs (
    id text PRIMARY KEY,
    zone_id text NOT NULL,
    recorded_at bigint NOT NULL,
    payload jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS anomaly_logs_timestamp_idx
    ON anomaly_logs (recorded_at DESC, id DESC);

CREATE TABLE IF NOT EXISTS chat_conversations (
    id text PRIMARY KEY,
    user_id text NOT NULL,
    updated_at bigint NOT NULL,
    payload jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS chat_conversations_user_idx
    ON chat_conversations (user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS plant_profiles (
    id text PRIMARY KEY,
    name text NOT NULL,
    updated_at bigint NOT NULL,
    payload jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS plant_profiles_name_idx
    ON plant_profiles (name ASC);
