#!/usr/bin/env python3
"""Check a bucket copied from the old project against a cutoff time. Read-only.

  check_bucket_copy.py OLD_BUCKET                 what the cutoff leaves out
  check_bucket_copy.py OLD_BUCKET NEW_BUCKET      also compare every copied file

Exits 1 if the copy has a missing, different or unexpected file.
"""
import json
import subprocess
import sys
from datetime import datetime

CUTOFF = "2026-12-23T00:00:00Z"  # keep equal to copy_cutoff in variables.tf


def when(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def listing(bucket, *flags):
    out = subprocess.run(
        ["gcloud", "storage", "objects", "list", f"gs://{bucket}/**",
         "--raw", "--format=json(name,generation,timeCreated,updated,crc32c)", *flags],
        check=True, stdout=subprocess.PIPE, text=True).stdout
    return json.loads(out or "[]")


def show(title, names):
    print(f"{title}: {len(names)}")
    for name in sorted(names):
        print(f"    {name}")


def main(old, new=None):
    cutoff = when(CUTOFF)
    objects = {o["name"]: o for o in listing(old)}
    if not objects:
        sys.exit(f"gs://{old} lists no files; check the name and your access")
    late = {n for n, o in objects.items() if when(o["timeCreated"]) >= cutoff}
    touched = {n for n, o in objects.items() if n not in late and when(o["updated"]) >= cutoff}
    keep = objects.keys() - late

    # Older versions replaced or deleted since the cutoff, until soft delete expires
    recoverable = {
        f"{o['name']}#{o['generation']}" for o in listing(old, "--soft-deleted")
        if when(o["timeCreated"]) < cutoff and o["name"] not in keep}

    print(f"gs://{old}: {len(objects)} files, cutoff {CUTOFF}")
    show("Left out, uploaded since the cutoff", late)
    show("Uploaded before the cutoff but metadata changed since; the copy may skip these", touched)
    show("Older version still recoverable from soft delete", recoverable)
    if new is None:
        return 0

    copied = {o["name"]: o for o in listing(new)}
    missing = keep - copied.keys()
    extra = copied.keys() - keep
    different = {n for n in keep & copied.keys() if objects[n]["crc32c"] != copied[n]["crc32c"]}
    print(f"\ngs://{new}: {len(copied)} files")
    show("Missing from the copy", missing)
    show("Different content", different)
    show("Not expected in the copy", extra)
    ok = not (missing or different or extra)
    print("OK" if ok else "NOT OK")
    return 0 if ok else 1


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    sys.exit(main(*sys.argv[1:]))
