"""Exercise the Swift provider with synthetic loopback responses. No credentials."""
import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

class Stub(BaseHTTPRequestHandler):
    attempts = 0
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        model = body["model"]
        prompt = body["messages"][-1]["content"]
        if self.path != "/v1/chat/completions" or self.headers.get("Authorization"):
            self.send_error(400)
            return
        if model == "writer":
            if prompt != "open notes add a new note and write a poetry" or "controls" in prompt:
                self.send_error(400)
                return
            chunks = ["Streetlight", "\nThe last bus hums", "\nthrough sleeping rain."]
        elif model == "navigation":
            task = json.loads(prompt)
            controls = json.loads(task["controls"])
            if any(item["name"] == "Delete" for item in controls):
                self.send_error(400)
                return
            routes = {"Visit": "", "Local routes": "Visit", "Cedar walk": "Local routes"}
            target = next((item for item in controls if item["name"] in routes
                           and routes[item["name"]] in task["completed"]), None)
            if not target:
                self.send_error(400)
                return
            result = json.dumps({"action": "press", "id": int(target["id"]), "more": True})
            chunks = [result[:9], result[9:]]
        elif prompt == "testing":
            chunks = ["Hello", " Mac"]
        else:
            self.send_error(400)
            return
        if model == "redirect":
            self.send_response(307)
            self.send_header("Location", "/elsewhere")
            self.end_headers()
            return
        if model in ("overloaded","transient"):
            Stub.attempts += 1
            if model == "overloaded" or Stub.attempts == 1:
                self.send_response(503)
                self.send_header("Retry-After", "0" if model == "transient" else "120")
                self.end_headers()
                return
        if model == "rate":
            self.send_error(429)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for token in chunks:
            payload = {"choices":[{"delta":{"content":token}}]}
            self.wfile.write(("data: "+json.dumps(payload)+"\n\n").encode())
        if model != "interrupted":
            self.wfile.write(b"data: [DONE]\n\n")

with ThreadingHTTPServer(("127.0.0.1", 0), Stub) as httpd:
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    temp = Path(".build/fixture-port")
    temp.parent.mkdir(exist_ok=True)
    temp.write_text(str(httpd.server_port))
    try:
        subprocess.run(["swift","test"],check=True)
    finally:
        temp.unlink(missing_ok=True)
        httpd.shutdown()
