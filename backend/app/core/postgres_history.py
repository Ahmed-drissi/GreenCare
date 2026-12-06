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
