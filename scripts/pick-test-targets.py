#!/usr/bin/env python3
"""Chooses the hostnames and selectors that testpages/blocking.html loads, from the pinned lists.

Run with `python3 -I scripts/pick-test-targets.py`. Selection is deterministic: candidates are
read from lists/ in sorted order and sampled at an even stride, so the same lists give the same
targets. Only hostnames and selectors are written (testpages/targets.json), never list text.

A host qualifies when a plain `||host^` filter (optionally `$third-party`) blocks it, no `@@`
exception names it, and it accepts a TLS connection now (so that, with blocking off, the
request really succeeds and the page can tell "blocked" from "unreachable"). A selector
qualifies when it is a generic `##.class` or `###id` hide rule.

With --verify-rules FILE (converter output, e.g. out/current/blocker-01.json) every chosen
target must also appear in a converted rule, which proves the list rule survived conversion.
"""
import argparse
import concurrent.futures
import hashlib
import json
import re
import socket
import ssl
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LISTS = ["lists/easylist.txt", "lists/easyprivacy.txt"]
HOST_RE = re.compile(r"\|\|([a-z0-9][a-z0-9.-]*\.[a-z]{2,})\^(\$third-party)?")
EXCEPTION_RE = re.compile(r"@@\|\|([a-z0-9][a-z0-9.-]*)")
SELECTOR_RE = re.compile(r"##(\.[A-Za-z][\w-]*|#[A-Za-z][\w-]*)")


def check_pinned():
    expected = {}
    for line in (ROOT / "lists/SHA256SUMS").read_text().splitlines():
        digest, name = line.split()
        expected[name] = digest
    for rel in LISTS:
        name = Path(rel).name
        actual = hashlib.sha256((ROOT / rel).read_bytes()).hexdigest()
        if expected.get(name) != actual:
            sys.exit(f"error: {rel} does not match lists/SHA256SUMS; run scripts/fetch-lists.sh")


def read_candidates():
    hosts, selectors, excepted = set(), set(), set()
    for rel in LISTS:
        for line in (ROOT / rel).read_text(encoding="utf-8").splitlines():
            if m := HOST_RE.fullmatch(line):
                hosts.add(m.group(1))
            elif m := SELECTOR_RE.fullmatch(line):
                selectors.add(m.group(1))
            elif m := EXCEPTION_RE.match(line):
                excepted.add(m.group(1))
    hosts = sorted(h for h in hosts if not any(h == e or h.endswith("." + e) for e in excepted))
    return hosts, sorted(selectors)


def reachable(host):
    """True when `host` completes a TLS handshake on 443 within a few seconds."""
    try:
        with socket.create_connection((host, 443), timeout=3) as sock:
            ctx = ssl.create_default_context()
            with ctx.wrap_socket(sock, server_hostname=host):
                return True
    except (OSError, ssl.SSLError):
        return False


def pick_hosts(candidates, count):
    # Sample the whole sorted list at an even stride, four times as many as needed, because
    # many ad hosts are dead; then keep the first `count` reachable ones from distinct domains.
    wanted = count * 4
    sample = [candidates[len(candidates) * i // wanted] for i in range(wanted)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        alive = list(pool.map(reachable, sample))
    chosen, domains = [], set()
    for host, ok in zip(sample, alive):
        domain = ".".join(host.split(".")[-2:])
        if ok and domain not in domains and len(chosen) < count:
            chosen.append(host)
            domains.add(domain)
    if len(chosen) < count:
        sys.exit(f"error: only {len(chosen)} reachable hosts found, wanted {count}")
    return chosen


def pick_selectors(candidates, count):
    stride = len(candidates) // count
    return [candidates[i * stride] for i in range(count)]


def verify(rules_path, hosts, selectors):
    rules = json.loads(Path(rules_path).read_text())
    filters = " ".join(r["trigger"]["url-filter"] for r in rules if r["action"]["type"] == "block")
    hides = {r["action"]["selector"] for r in rules if r["action"]["type"] == "css-display-none"}
    missing = [h for h in hosts if h.replace(".", "\\.") not in filters]
    missing += [s for s in selectors if not any(s in sel.split(",") for sel in hides)]
    if missing:
        sys.exit(f"error: targets without a converted rule: {missing}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--count", type=int, default=20, help="resources and elements, each")
    parser.add_argument("--verify-rules", metavar="FILE")
    args = parser.parse_args()

    check_pinned()
    host_candidates, selector_candidates = read_candidates()
    hosts = pick_hosts(host_candidates, args.count)
    selectors = pick_selectors(selector_candidates, args.count)
    if args.verify_rules:
        verify(args.verify_rules, hosts, selectors)

    out = ROOT / "testpages/targets.json"
    out.write_text(json.dumps({"hosts": hosts, "selectors": selectors}, indent=2) + "\n")
    print(f"wrote {out.relative_to(ROOT)}: {len(hosts)} hosts, {len(selectors)} selectors")


if __name__ == "__main__":
    main()
