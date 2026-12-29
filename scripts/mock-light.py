#!/usr/bin/env python3
"""A pretend Elgato Key Light for trying Alight without hardware.

Usage: scripts/mock-light.py [port] [name] [--service TYPE]
Answers the light's HTTP API and announces itself with Bonjour. Stop with Ctrl-C.
Port 0 picks a free one.

To simulate faults, PUT any of these keys to /mock. GET /mock shows them, plus
every change received:
  fault   null, "drop" (hang up without answering), "error" (HTTP 500) or "garbage" (not JSON)
  delay   seconds to wait before answering a change
  info    replaces the accessory-info reply
  lights  replaces the list of lights
"""
import argparse
import json
import signal
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from socketserver import TCPServer

parser = argparse.ArgumentParser()
parser.add_argument("port", nargs="?", type=int, default=9123)
parser.add_argument("name", nargs="?", default="Mock Key Light")
parser.add_argument("--service", default="_elg._tcp", help="Bonjour type to announce")
options = parser.parse_args()
mock = {"fault": None, "delay": 0, "changes": [], "identified": 0,
        "lights": [{"on": 0, "brightness": 20, "temperature": 213}]}


class Server(ThreadingHTTPServer):
    def server_bind(self):
        TCPServer.server_bind(self)  # HTTPServer's version does a slow name lookup
        self.server_name, self.server_port = self.server_address[:2]


class Handler(BaseHTTPRequestHandler):
    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        return json.loads(self.rfile.read(int(self.headers["Content-Length"])))

    def failed(self):
        """Acts out the current fault, if there is one."""
        if mock["fault"] == "error":
            self.reply({}, 500)
        elif mock["fault"] == "garbage":
            self.reply("not a light")
        elif mock["fault"] == "drop":
            self.close_connection = True
        return mock["fault"] is not None

    def do_GET(self):
        if self.path == "/mock":
            self.reply(mock)
        elif self.failed():
            pass
        elif self.path == "/elgato/lights":
            self.reply({"numberOfLights": len(mock["lights"]), "lights": mock["lights"]})
        elif self.path == "/elgato/accessory-info":
            self.reply(mock["info"])
        else:
            self.reply({}, 404)

    def do_PUT(self):
        body = self.body()
        if self.path == "/mock":
            mock.update(body)
            return self.reply(mock)
        if self.failed():
            return
        time.sleep(mock["delay"])
        change, light = body["lights"][0], mock["lights"][0]
        light.update(change)
        mock["changes"].append(change)
        print("changed", json.dumps(change), "->", json.dumps(light), flush=True)
        self.reply({"numberOfLights": 1, "lights": mock["lights"]})

    def do_POST(self):
        mock["identified"] += 1
        print("identify", flush=True)
        self.reply({})

    def log_message(self, *args):
        pass


# Treat a plain kill like Ctrl-C, so the announcement below never outlives us.
signal.signal(signal.SIGTERM, signal.default_int_handler)

server = Server(("", options.port), Handler)
port = server.server_port
mock["info"] = {"productName": "Elgato Key Light", "displayName": options.name, "serialNumber": f"MOCK{port}"}
bonjour = subprocess.Popen(["dns-sd", "-R", options.name, options.service, "local", str(port)], stdout=subprocess.DEVNULL)
print("listening on", port, flush=True)
try:
    server.serve_forever()
except KeyboardInterrupt:
    pass
finally:
    bonjour.terminate()
