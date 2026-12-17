#!/usr/bin/env python3
"""Serves the blocking test page on http://127.0.0.1:8765 and stores what the page reports.

Run with `python3 -I testpages/serve.py [PORT]` (standard library only, stop with Ctrl-C).
The port defaults to 8765; the server only listens on 127.0.0.1.

  GET  /blocking.html[?label=NAME]  the test page; NAME tags the run (for example "on", "control")
  GET  /targets.json                hostnames and selectors the page tests
  POST /result                      JSON from the page, saved as testpages/results/<time>-<label>.json
"""
import itertools
import json
import re
import sys
import time
from functools import partial
from http.server import HTTPServer, SimpleHTTPRequestHandler
from pathlib import Path

HERE = Path(__file__).resolve().parent
RESULTS = HERE / "results"
PORT = 8765
MAX_BODY = 1_000_000
_counter = itertools.count(1)
SERVED = {"/blocking.html", "/targets.json", "/"}


class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path not in SERVED:
            self.send_error(404)
            return
        if path == "/":
            self.path = "/blocking.html"
        super().do_GET()

    def do_POST(self):
        if self.path != "/result":
            self.send_error(404)
            return
        try:
            length = int(self.headers.get("Content-Length", ""))
        except ValueError:
            self.send_error(411)
            return
        if not 0 < length <= MAX_BODY:
            self.send_error(413)
            return
        content_type = self.headers.get("Content-Type", "").split(";")[0].strip().lower()
        if content_type != "application/json":
            self.send_error(415, "Content-Type must be application/json")
            return
        try:
            body = json.loads(self.rfile.read(length))
        except (json.JSONDecodeError, UnicodeDecodeError):
            self.send_error(400, "body is not JSON")
            return
        if not isinstance(body, dict):
            self.send_error(400, "body must be a JSON object")
            return
        label = re.sub(r"[^A-Za-z0-9_-]", "", str(body.get("label", "run")))[:32] or "run"
        RESULTS.mkdir(exist_ok=True)
        # Seconds plus a counter: two results in the same second never overwrite each other.
        name = f"{time.strftime('%Y%m%d-%H%M%S')}-{next(_counter):03d}-{label}.json"
        (RESULTS / name).write_text(json.dumps(body, indent=2) + "\n")
        print(f"saved results/{name}", flush=True)
        self.send_response(204)
        self.end_headers()

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, fmt, *args):
        print(fmt % args, flush=True)


def main():
    port = PORT
    if len(sys.argv) > 2:
        sys.exit("usage: serve.py [PORT]")
    if len(sys.argv) == 2:
        try:
            port = int(sys.argv[1])
        except ValueError:
            sys.exit(f"error: port must be a number, got {sys.argv[1]!r}")
    handler = partial(Handler, directory=str(HERE))
    try:
        server = HTTPServer(("127.0.0.1", port), handler)
    except OSError as exc:
        sys.exit(f"error: cannot listen on 127.0.0.1:{port}: {exc} (is serve.py already running?)")
    print(f"serving http://127.0.0.1:{port}/blocking.html", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
