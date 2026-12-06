"""Copy legacy telemetry history into PostgreSQL without modifying its source."""

import argparse
import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import firebase_admin
from firebase_admin import credentials, firestore

from app.core.config import get_settings
from app.core.firebase import _to_unix_timestamp
from app.core.postgres_history import PostgresHistory


def firestore_records(credentials_path: Path) -> Iterator[dict[str, Any]]:
    application = firebase_admin.initialize_app(credentials.Certificate(str(credentials_path)))
    try:
        collection = firestore.client(application).collection("telemetry_history")
        for document in collection.stream():
            yield document.to_dict() | {"id": document.id}
    finally:
        firebase_admin.delete_app(application)


def normalize_history_record(record: dict[str, Any]) -> dict[str, Any]:
    timestamp = _to_unix_timestamp(record["timestamp"])
    if timestamp <= 0 or not record["zone_id"]:
        raise ValueError("History records require a zone ID and a positive Unix timestamp")
    return record | {
        "timestamp": timestamp,
        "id": record.get("id") or f"snapshot:{record['zone_id']}:{timestamp}",
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--json", type=Path, help="Legacy GreenCare local_store.json")
    source.add_argument("--firestore", action="store_true", help="Read the legacy telemetry_history collection")
    args = parser.parse_args()
    settings = get_settings()
    if not settings.history_conninfo:
        parser.error("Set HISTORY_DATABASE_URL or PGHOST and libpq credentials")

    if args.firestore:
        credentials_path = settings.resolved_firebase_credentials_path
        if credentials_path is None:
            parser.error("Set FIREBASE_CREDENTIALS_PATH to a readable service account JSON file")
        records = firestore_records(credentials_path)
    else:
        data = json.loads(args.json.read_text(encoding="utf-8"))
        records = data["firestore"]["telemetry_history"]

    history = PostgresHistory(settings.history_conninfo)
    history.initialize()
    inserted = history.insert(normalize_history_record(record) for record in records)
    print(f"Imported {inserted} new telemetry history records.")


if __name__ == "__main__":
    main()
