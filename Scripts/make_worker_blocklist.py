#!/usr/bin/env python3
"""Embed the bundled blocklist in worker/src/index.js as gzip + base64.

The Worker's DNS endpoint (used by the installed DNS profile) blocks the same
hosts as the filter VPN. Cloudflare limits a Worker script's size, so the list
is sorted, gzipped and base64 encoded, then decoded once per isolate on the
first DNS query.

Usage:
    python3 Scripts/make_worker_blocklist.py
"""

from __future__ import annotations

import base64
import gzip
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "IOS" / "NetlockVPN" / "blocklist.txt"
WORKER = ROOT / "worker" / "src" / "index.js"
MARKER = '"__NETLOCK_BLOCKLIST_GZIP_BASE64__"'
CONST = re.compile(r'(const DNS_BUNDLED_LIST_GZIP = ")[^"]*(";)')


def main() -> None:
    names = sorted(
        {
            line.strip().lower()
            for line in SOURCE.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        }
    )
    raw = "\n".join(names).encode("utf-8")
    encoded = base64.b64encode(gzip.compress(raw, 9)).decode("ascii")

    text = WORKER.read_text(encoding="utf-8")
    if MARKER in text:
        text = text.replace(MARKER, f'"{encoded}"', 1)
    elif CONST.search(text):
        text = CONST.sub(lambda m: m.group(1) + encoded + m.group(2), text, count=1)
    else:
        raise SystemExit("DNS_BUNDLED_LIST_GZIP not found in worker/src/index.js")
    WORKER.write_text(text, encoding="utf-8")
    print(f"{len(names)} hosts, {len(encoded)} base64 bytes written to {WORKER.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
