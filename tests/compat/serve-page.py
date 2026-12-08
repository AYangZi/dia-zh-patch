"""Serve the two literal browser fixtures on loopback, with no filesystem access."""
import http.server
import pathlib
import sys

class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        labels = {"/first": "DiaLocaleSmoke921", "/second": "DiaLocaleSecond921"}
        label = labels.get(self.path)
        if not label:
            self.send_error(404)
            return
        body = f"<!doctype html><title>{label}</title><h1>{label}</h1>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        print("Requested", self.path, flush=True)

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
pathlib.Path(sys.argv[1]).write_text(f"http://127.0.0.1:{server.server_port}/first")
server.serve_forever()
