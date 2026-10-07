import http.server, sys, time, threading, pathlib
class Quiet(http.server.SimpleHTTPRequestHandler):
    retry_lock = threading.Lock()
    retry_attempts = 0
    def log_message(self, *args): pass
    def send_head(self):
        if self.path.startswith("/slow-"): time.sleep(30)
        if self.path == "/transient-best.webm":
            if self.command == "GET":
                with self.retry_lock:
                    Quiet.retry_attempts += 1
                    pathlib.Path(self.directory, "transient-attempts.txt").write_text(str(Quiet.retry_attempts))
                    first = Quiet.retry_attempts == 1
                if first:
                    self.send_error(403, "Synthetic transient public-media failure")
                    return None
            self.path = "/best.webm"
        return super().send_head()
server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), lambda *args, **kwargs: Quiet(*args, directory=sys.argv[1], **kwargs))
print(server.server_port, flush=True)
server.serve_forever()
