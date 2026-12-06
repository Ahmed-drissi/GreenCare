import os
from uuid import uuid4

import psycopg
import pytest
from psycopg import sql
from psycopg.conninfo import make_conninfo

from app.core.config import Settings
from app.core.firebase import DataStore
from app.core.postgres_history import PostgresHistory
from app.tasks.archiver import archive_telemetry_snapshot
from app.tasks.import_history import normalize_history_record


def test_postgres_archive_import_and_filtered_history(tmp_path):
    conninfo = os.getenv("TEST_HISTORY_DATABASE_URL")
    if not conninfo:
        pytest.skip("Set TEST_HISTORY_DATABASE_URL for the PostgreSQL integration test")

    schema = f"test_history_{uuid4().hex}"
    with psycopg.connect(conninfo, autocommit=True) as connection:
        connection.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(schema)))
        try:
            scoped_conninfo = make_conninfo(conninfo, options=f"-c search_path={schema}")
            settings = Settings(DEMO_MODE=True, HISTORY_DATABASE_URL=scoped_conninfo)
            store = DataStore(settings=settings, local_store_path=tmp_path / "local.json")
            snapshot = archive_telemetry_snapshot(store)
            assert len(snapshot) == 4
            archive_telemetry_snapshot(store)
            assert store.query_telemetry_history() == sorted(
                snapshot, key=lambda row: (row["timestamp"], row["id"])
            )

            zone = snapshot[0]["zone_id"]
            timestamp = snapshot[0]["timestamp"]
            legacy = normalize_history_record(
                {"id": "legacy-record", "zone_id": zone, "timestamp": timestamp - 10, "temperature": 18.0}
            )
            history = PostgresHistory(scoped_conninfo)
            assert history.insert([legacy]) == 1
            assert history.insert([legacy]) == 0
            assert store.query_telemetry_history(zone, timestamp - 10, timestamp) == [legacy, snapshot[0]]
            assert store.query_telemetry_history(zone, limit=1) == [snapshot[0]]
            assert store.query_telemetry_history(zone, end_ts=timestamp - 10) == [legacy]
        finally:
            connection.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(schema)))
