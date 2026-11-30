"""best-window: a tiny read-only API for watt-next.
Reads the public latest.json (last 24 h of French grid carbon intensity)
and returns the cleanest window of N hours. Standard library only."""
import json, os, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

SITE_URL = os.environ.get("SITE_URL", "").rstrip("/")  # comes from config, never hard-coded
PORT = int(os.environ.get("PORT", "8080"))
VERSION = "0.2.0"                                        
POINTS_PER_HOUR = 4                                      # one reading every 15 minutes

def load_points():
    with urllib.request.urlopen(f"{SITE_URL}/data/latest.json", timeout=5) as r:
        data = json.load(r)
    points = [p for p in data["points"] if p.get("co2") is not None]
    return sorted(points, key=lambda p: p["t"])          # oldest first

def best_window(points, hours):
    size = hours * POINTS_PER_HOUR
    best = None
    for i in range(len(points) - size + 1):              # slide a window over the readings
        window = points[i:i + size]
        avg = sum(p["co2"] for p in window) / size
        if best is None or avg < best["avg"]:
            best = {"avg": avg, "start": window[0]["t"], "last": window[-1]["t"]}
    return best

class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body):
        payload = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/healthz":                       # for the Kubernetes probes (K2)
            return self._send(200, {"status": "ok", "version": VERSION})
        if url.path != "/best-window":
            return self._send(404, {"error": "not found"})
        try:
            hours = int(parse_qs(url.query).get("hours", ["2"])[0])
            if not 1 <= hours <= 12:
                raise ValueError
        except ValueError:
            return self._send(400, {"error": "hours must be an integer from 1 to 12"})
        try:
            points = load_points()
        except Exception as e:                           # site unreachable, bad JSON...
            return self._send(503, {"error": f"data unavailable: {e.__class__.__name__}"})
        best = best_window(points, hours)
        if best is None:
            return self._send(503, {"error": "not enough data"})
        return self._send(200, {
            "version": VERSION,
            "hours": hours,
            "window_start": best["start"],
            "window_last_reading": best["last"],
            "avg_g_co2_per_kwh": round(best["avg"], 1),
            "based_on": "observed data, last 24 h",
        })

if __name__ == "__main__":
    if not SITE_URL:
        raise SystemExit("SITE_URL is not set")
    ThreadingHTTPServer(("", PORT), Handler).serve_forever()
