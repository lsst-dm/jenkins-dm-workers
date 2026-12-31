#!/usr/bin/env python3
"""Fill OpenBao with the values Jenkins reads, asking for each missing one.

  kubectl port-forward -n openbao svc/openbao 8200:8200
  load_jenkins_secrets.py path/to/jenkins/values.yaml [--check]

The list comes from the ${secret/...} references in the Jenkins values file. Input is
not shown. Enter @file to use a file's contents (keys, JSON), or nothing to skip a value.
Values already in OpenBao are kept. --check only lists what is missing.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.request
from collections import defaultdict
from getpass import getpass

ADDR = os.environ.get("BAO_ADDR", "http://127.0.0.1:8200")


def call(method, path, token, body=None):
    request = urllib.request.Request(
        f"{ADDR}/v1/{path}", method=method, headers={"X-Vault-Token": token},
        data=None if body is None else json.dumps(body).encode())
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        if error.code == 404 and method == "GET":
            return None
        sys.exit(f"{method} {path}: HTTP {error.code} {error.read().decode()}")
    except urllib.error.URLError as error:
        sys.exit(f"Cannot reach {ADDR} ({error.reason}). Is the port-forward running?")


def wanted(values_file):
    keys = defaultdict(list)
    with open(values_file) as lines:
        for line in lines:
            if line.lstrip().startswith("#"):
                continue
            for path, key in re.findall(r"\$\{secret/([^}]+)/([^}/]+)\}", line):
                if key not in keys[path]:
                    keys[path].append(key)
    return keys


def ask(label):
    while True:
        value = getpass(f"{label}: ")
        if not value.startswith("@"):
            return value
        try:
            with open(os.path.expanduser(value[1:])) as file:
                return file.read()
        except OSError as error:
            print(f"  {error}")


def main(values_file, check):
    keys = wanted(values_file)
    if not keys:
        sys.exit(f"No ${{secret/...}} references in {values_file}")
    token = os.environ.get("BAO_TOKEN") or getpass("OpenBao token: ")
    missing = []
    for path, names in keys.items():
        found = call("GET", f"secret/data/{path}", token)
        data = (found and found["data"]["data"]) or {}
        version = found["data"]["metadata"]["version"] if found else 0
        new = {}
        for name in names:
            if data.get(name):
                continue
            value = "" if check else ask(f"{path}/{name}")
            if value:
                new[name] = value
            else:
                missing.append(f"{path}/{name}")
        if new:
            # cas makes the write fail if someone else changed the secret meanwhile
            call("POST", f"secret/data/{path}", token,
                 {"options": {"cas": version}, "data": {**data, **new}})
            print(f"  saved {path}: {', '.join(new)}")
    print(f"\n{len(missing)} of {sum(map(len, keys.values()))} values missing")
    for name in missing:
        print(f"  {name}")
    return 1 if missing else 0


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--check"]
    if len(args) != 1:
        sys.exit(__doc__)
    sys.exit(main(args[0], "--check" in sys.argv))
