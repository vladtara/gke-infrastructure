"""Serve a small, fail-closed GCP price book to the open-source Infracost CLI."""
import hashlib
import json
import os
import secrets
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

# USD, us-central1, on demand. Sources and units are listed in README.md.
VM = {"/^e2-standard-2$/i": "0.06701142", "/^e2-standard-4$/i": "0.13402284"}


def price(variables):
    p = variables["productFilter"]
    key = (p["vendorName"], p["service"], p["region"], p["productFamily"])
    attr, = p["attributeFilters"]
    if key == ("gcp", "Compute Engine", "us-central1", "Compute Instance"):
        if attr["key"] == "machineType" and variables["priceFilter"]["purchaseOption"] == "on_demand":
            return VM[attr["value_regex"]]
    if key == ("gcp", "Compute Engine", "us-central1", "Storage"):
        if attr == {"key": "description", "value_regex": "/^Balanced PD Capacity/"}:
            return "0.10"  # GiB-month
    if key == ("gcp", "Kubernetes Engine", "global", "Compute"):
        if attr.get("value") in ("Zonal Kubernetes Clusters", "Regional Kubernetes Clusters"):
            return "0.10"  # cluster-hour before credits
    raise ValueError(f"Unsupported price filter: {variables}")


def lookup(query):
    if not query["query"]:  # CLI connection check
        return {"data": {}}
    usd = price(query["variables"])
    ref = hashlib.sha256(json.dumps(query["variables"], sort_keys=True).encode()).hexdigest()
    return {"data": {"products": [{"prices": [{"priceHash": ref, "USD": usd}]}]}}


class Prices(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path == "/event":  # Do not forward telemetry from the lab.
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"{}")
            return
        if self.path != "/graphql":
            self.send_error(404)
            return
        if not secrets.compare_digest(self.headers.get("X-Api-Key", ""), os.environ["INFRACOST_API_KEY"]):
            self.send_error(403)
            return
        try:
            queries = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            result = json.dumps([lookup(q) for q in queries]).encode()
        except (KeyError, ValueError, TypeError) as error:
            print(error, file=sys.stderr, flush=True)
            self.send_error(422)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(result)


if __name__ == "__main__":
    with HTTPServer(("127.0.0.1", 0), Prices) as server:
        Path(sys.argv[1]).write_text(str(server.server_port))
        server.serve_forever()
