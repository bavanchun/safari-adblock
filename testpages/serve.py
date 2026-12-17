#!/usr/bin/env python3
"""Serves the blocking test page on http://127.0.0.1:8765 and stores what the page reports.

Run with `python3 -I testpages/serve.py` (standard library only, stop with Ctrl-C).

  GET  /blocking.html[?label=NAME]  the test page; NAME tags the run (for example "on", "control")
  GET  /targets.json                hostnames and selectors the page tests
  POST /result                      JSON from the page, saved as testpages/results/<time>-<label>.json
"""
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
        try:
            body = json.loads(self.rfile.read(length))
        except json.JSONDecodeError:
            self.send_error(400, "body is not JSON")
            return
        label = re.sub(r"[^A-Za-z0-9_-]", "", str(body.get("label", "run")))[:32] or "run"
        RESULTS.mkdir(exist_ok=True)
        name = f"{time.strftime('%Y%m%d-%H%M%S')}-{label}.json"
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
    handler = partial(Handler, directory=str(HERE))
    try:
        server = HTTPServer(("127.0.0.1", PORT), handler)
    except OSError as exc:
        sys.exit(f"error: cannot listen on 127.0.0.1:{PORT}: {exc} (is serve.py already running?)")
    print(f"serving http://127.0.0.1:{PORT}/blocking.html", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
