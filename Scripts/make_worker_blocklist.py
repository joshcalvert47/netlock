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
GAMBLING_SOURCE = ROOT / "IOS" / "NetlockVPN" / "gambling.txt"
WORKER = ROOT / "worker" / "src" / "index.js"
MARKER = '"__NETLOCK_BLOCKLIST_GZIP_BASE64__"'
CONST = re.compile(r'(const DNS_BUNDLED_LIST_GZIP = ")[^"]*(";)')
GAMBLING_CONST = re.compile(r'(const DNS_GAMBLING_LIST_GZIP = ")[^"]*(";)')


def encode(path: Path) -> tuple[int, str]:
    names = sorted(
        {
            line.strip().lower()
            for line in path.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        }
    )
    raw = "\n".join(names).encode("utf-8")
    return len(names), base64.b64encode(gzip.compress(raw, 9)).decode("ascii")


def main() -> None:
    text = WORKER.read_text(encoding="utf-8")

    count, encoded = encode(SOURCE)
    if MARKER in text:
        text = text.replace(MARKER, f'"{encoded}"', 1)
    elif CONST.search(text):
        text = CONST.sub(lambda m: m.group(1) + encoded + m.group(2), text, count=1)
    else:
        raise SystemExit("DNS_BUNDLED_LIST_GZIP not found in worker/src/index.js")

    gambling_count, gambling_encoded = encode(GAMBLING_SOURCE)
    if GAMBLING_CONST.search(text):
        text = GAMBLING_CONST.sub(lambda m: m.group(1) + gambling_encoded + m.group(2), text, count=1)
    else:
        raise SystemExit("DNS_GAMBLING_LIST_GZIP not found in worker/src/index.js")

    WORKER.write_text(text, encoding="utf-8")
    print(f"{count} hosts, {len(encoded)} base64 bytes written to {WORKER.relative_to(ROOT)}")
    print(f"{gambling_count} gambling hosts, {len(gambling_encoded)} base64 bytes written")


if __name__ == "__main__":
    main()
