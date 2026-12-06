"""PostgreSQL persistence for archived telemetry."""

from collections.abc import Iterable
from pathlib import Path
from typing import Any

import psycopg
from psycopg.types.json import Jsonb


class PostgresHistory:
    def __init__(self, conninfo: str) -> None:
        self.conninfo = conninfo

    def initialize(self) -> None:
        migration = Path(__file__).with_name("telemetry_history.sql").read_text(encoding="utf-8")
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            # Serialize schema creation when multiple processes start together.
            connection.execute("SELECT pg_advisory_xact_lock(hashtext('greencare.telemetry_history'))")
            connection.execute(migration)

    def insert(self, records: Iterable[dict[str, Any]]) -> int:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection, connection.cursor() as cursor:
            cursor.executemany(
                """
                INSERT INTO telemetry_history (id, zone_id, recorded_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO NOTHING
                """,
                (
                    (record["id"], record["zone_id"], record["timestamp"], Jsonb(record))
                    for record in records
                ),
            )
            return cursor.rowcount

    def query(
        self, zone_id: str | None, start_ts: int | None, end_ts: int | None, limit: int
    ) -> list[dict[str, Any]]:
        filters = [
            (condition, value)
            for condition, value in (
                ("zone_id = %s", zone_id or None),
                ("recorded_at >= %s", start_ts),
                ("recorded_at <= %s", end_ts),
            )
            if value is not None
        ]
        where = " AND ".join(condition for condition, _ in filters) or "TRUE"
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            rows = connection.execute(
                f"""
                SELECT payload FROM telemetry_history WHERE {where}
                ORDER BY recorded_at DESC, id DESC LIMIT %s
                """,
                (*[value for _, value in filters], limit),
            ).fetchall()
        return [payload for (payload,) in reversed(rows)]

    def get_active_anomalies(self) -> dict[str, dict[str, Any]]:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            rows = connection.execute(
                "SELECT id, payload FROM active_anomalies ORDER BY recorded_at DESC, id ASC"
            ).fetchall()
        return {row_id: payload for row_id, payload in rows}

    def upsert_active_anomaly(self, alert_id: str, payload: dict[str, Any]) -> None:
        zone_id = str(payload.get("zone_id") or "")
        recorded_at = int(payload.get("timestamp") or 0)
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            connection.execute(
                """
                INSERT INTO active_anomalies (id, zone_id, recorded_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    zone_id = EXCLUDED.zone_id,
                    recorded_at = EXCLUDED.recorded_at,
                    payload = EXCLUDED.payload
                """,
                (alert_id, zone_id, recorded_at, Jsonb(payload)),
            )

    def get_active_anomaly(self, alert_id: str) -> dict[str, Any] | None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT payload FROM active_anomalies WHERE id = %s",
                (alert_id,),
            ).fetchone()
        return row[0] if row else None

    def list_anomaly_logs(self, zone_id: str | None = None, limit: int = 100) -> list[dict[str, Any]]:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            if zone_id:
                rows = connection.execute(
                    """
                    SELECT payload FROM anomaly_logs
                    WHERE zone_id = %s
                    ORDER BY recorded_at DESC, id DESC
                    LIMIT %s
                    """,
                    (zone_id, limit),
                ).fetchall()
            else:
                rows = connection.execute(
                    """
                    SELECT payload FROM anomaly_logs
                    ORDER BY recorded_at DESC, id DESC
                    LIMIT %s
                    """,
                    (limit,),
                ).fetchall()
        return [payload for (payload,) in rows]

    def append_anomaly_log(self, doc: dict[str, Any]) -> None:
        log_id = str(doc["id"])
        zone_id = str(doc.get("zone_id") or "")
        recorded_at = int(doc.get("timestamp") or 0)
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            connection.execute(
                """
                INSERT INTO anomaly_logs (id, zone_id, recorded_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    zone_id = EXCLUDED.zone_id,
                    recorded_at = EXCLUDED.recorded_at,
                    payload = EXCLUDED.payload
                """,
                (log_id, zone_id, recorded_at, Jsonb(doc)),
            )

    def get_conversation_raw(self, conv_id: str) -> dict[str, Any] | None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT payload FROM chat_conversations WHERE id = %s",
                (conv_id,),
            ).fetchone()
        return row[0] if row else None

    def get_conversation(self, conv_id: str, user_id: str) -> dict[str, Any] | None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT payload FROM chat_conversations WHERE id = %s AND user_id = %s",
                (conv_id, user_id),
            ).fetchone()
        return row[0] if row else None

    def upsert_conversation(self, conv_id: str, user_id: str, updated_at: int, payload: dict[str, Any]) -> None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            connection.execute(
                """
                INSERT INTO chat_conversations (id, user_id, updated_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    updated_at = EXCLUDED.updated_at,
                    payload = EXCLUDED.payload
                """,
                (conv_id, user_id, updated_at, Jsonb(payload)),
            )

    def list_conversations(self, user_id: str) -> list[dict[str, Any]]:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            rows = connection.execute(
                """
                SELECT payload FROM chat_conversations
                WHERE user_id = %s
                ORDER BY updated_at DESC, id DESC
                """,
                (user_id,),
            ).fetchall()
        return [payload for (payload,) in rows]

    def delete_conversation(self, conv_id: str, user_id: str) -> bool:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            cur = connection.execute(
                "DELETE FROM chat_conversations WHERE id = %s AND user_id = %s",
                (conv_id, user_id),
            )
            return cur.rowcount > 0

    def list_plant_profiles(self) -> list[dict[str, Any]]:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            rows = connection.execute(
                "SELECT payload FROM plant_profiles ORDER BY name ASC, id ASC"
            ).fetchall()
        return [payload for (payload,) in rows]

    def get_plant_profile(self, plant_id: str) -> dict[str, Any] | None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT payload FROM plant_profiles WHERE id = %s",
                (plant_id,),
            ).fetchone()
        return row[0] if row else None

    def upsert_plant_profile(
        self, plant_id: str, name: str, updated_at: int, payload: dict[str, Any]
    ) -> None:
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection:
            connection.execute(
                """
                INSERT INTO plant_profiles (id, name, updated_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    name = EXCLUDED.name,
                    updated_at = EXCLUDED.updated_at,
                    payload = EXCLUDED.payload
                """,
                (plant_id, name, updated_at, Jsonb(payload)),
            )

    def upsert_plant_profiles_bulk(self, profiles: list[dict[str, Any]]) -> None:
        if not profiles:
            return
        with psycopg.connect(self.conninfo, connect_timeout=5) as connection, connection.cursor() as cursor:
            cursor.executemany(
                """
                INSERT INTO plant_profiles (id, name, updated_at, payload)
                VALUES (%s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    name = EXCLUDED.name,
                    updated_at = EXCLUDED.updated_at,
                    payload = EXCLUDED.payload
                """,
                (
                    (
                        str(p["id"]),
                        str(p["name"]),
                        int(p.get("updated_at") or 0),
                        Jsonb(p),
                    )
                    for p in profiles
                ),
            )
