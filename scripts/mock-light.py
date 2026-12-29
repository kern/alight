#!/usr/bin/env python3
"""A pretend Elgato Key Light for trying Alight without hardware.

Usage: scripts/mock-light.py [port] [name]
Answers the light's HTTP API and announces itself with Bonjour. Stop with Ctrl-C.
"""
import json
import signal
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

port = int(sys.argv[1]) if len(sys.argv) > 1 else 9123
name = sys.argv[2] if len(sys.argv) > 2 else "Mock Key Light"
state = {"on": 0, "brightness": 20, "temperature": 213}


class Handler(BaseHTTPRequestHandler):
    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/elgato/lights":
            self.reply({"numberOfLights": 1, "lights": [state]})
        elif self.path == "/elgato/accessory-info":
            self.reply({"productName": "Elgato Key Light", "displayName": name, "serialNumber": f"MOCK{port}"})
        else:
            self.reply({}, 404)

    def do_PUT(self):
        change = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["lights"][0]
        state.update(change)
        print("changed", json.dumps(change), "->", json.dumps(state), flush=True)
        self.reply({"numberOfLights": 1, "lights": [state]})

    def do_POST(self):
        print("identify", flush=True)
        self.reply({})

    def log_message(self, *args):
        pass


# Treat a plain kill like Ctrl-C, so the announcement below never outlives us.
signal.signal(signal.SIGTERM, signal.default_int_handler)

bonjour = subprocess.Popen(["dns-sd", "-R", name, "_elg._tcp", "local", str(port)], stdout=subprocess.DEVNULL)
try:
    HTTPServer(("", port), Handler).serve_forever()
except KeyboardInterrupt:
    pass
finally:
    bonjour.terminate()
