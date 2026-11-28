#!/usr/bin/env python3
"""Upload a staged tapbook package to ECS and refresh catalog.json."""

from __future__ import annotations

import argparse
import json
import subprocess
import tarfile
import tempfile
from pathlib import Path

DEFAULT_HOST = "root@8.163.45.100"
DEFAULT_REMOTE = "/opt/acquireenglish/services/api/media/reading/tapbooks"


def _run(cmd: list[str]) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)


def merge_catalog(existing: dict | None, entry: dict) -> dict:
    catalog = {"version": 1, "namespace": "reading", "root": "tapbooks", "books": []}
    if isinstance(existing, dict) and isinstance(existing.get("books"), list):
        catalog["books"] = [
            row
            for row in existing["books"]
            if isinstance(row, dict) and row.get("book_id") != entry["book_id"]
        ]
    catalog["books"].append(entry)
    catalog["books"].sort(key=lambda row: row.get("book_id") or "")
    catalog["count"] = len(catalog["books"])
    return catalog


def upload_package(
    package: Path,
    *,
    host: str,
    remote_root: str,
    dry_run: bool = False,
) -> None:
    package = package.resolve()
    manifest = package / "manifest.ae.json"
    if not manifest.is_file():
        raise FileNotFoundError(f"missing {manifest}")
    sidecar = json.loads(manifest.read_text(encoding="utf-8"))
    book_id = sidecar["book_id"]
    entry = sidecar["catalog_entry"]
    remote_book = f"{remote_root.rstrip('/')}/{book_id}"

    if dry_run:
        print(f"would upload {package} -> {host}:{remote_book}")
        print(json.dumps(entry, ensure_ascii=False, indent=2))
        return

    with tempfile.TemporaryDirectory() as tmp:
        archive = Path(tmp) / f"{book_id}.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(package, arcname=".")
        _run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                host,
                f"rm -rf {remote_book} && mkdir -p {remote_book}",
            ]
        )
        remote_archive = f"/tmp/{book_id}.tar.gz"
        _run(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                str(archive),
                f"{host}:{remote_archive}",
            ]
        )
        _run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                host,
                f"tar -xzf {remote_archive} -C {remote_book} && rm -f {remote_archive}",
            ]
        )

    with tempfile.TemporaryDirectory() as tmp:
        catalog_local = Path(tmp) / "catalog.json"
        try:
            _run(
                [
                    "scp",
                    "-o",
                    "BatchMode=yes",
                    f"{host}:{remote_root}/catalog.json",
                    str(catalog_local),
                ]
            )
            existing = json.loads(catalog_local.read_text(encoding="utf-8"))
        except subprocess.CalledProcessError:
            existing = None
        catalog = merge_catalog(existing, entry)
        catalog_local.write_text(
            json.dumps(catalog, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        _run(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                str(catalog_local),
                f"{host}:{remote_root}/catalog.json",
            ]
        )
    print(f"uploaded {book_id}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package_dir", type=Path)
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--remote", default=DEFAULT_REMOTE)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    upload_package(
        args.package_dir,
        host=args.host,
        remote_root=args.remote,
        dry_run=args.dry_run,
    )


if __name__ == "__main__":
    main()