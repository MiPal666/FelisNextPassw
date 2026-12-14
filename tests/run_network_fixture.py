#!/usr/bin/env python3
"""Loopback-only HTTPS fixture; generates disposable CA, never changes OS trust."""
import http.server
from pathlib import Path
import ssl
import shutil
import subprocess
import sys
import tempfile
import threading


def openssl(*args, cwd):
    subprocess.run(["openssl", *args], cwd=cwd, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def certificates(directory):
    directory.joinpath("ca.cnf").write_text(
        "[req]\ndistinguished_name=dn\nprompt=no\nx509_extensions=ext\n"
        "[dn]\nCN=Felis synthetic fixture CA\n"
        "[ext]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n")
    directory.joinpath("server.ext").write_text(
        "basicConstraints=critical,CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\n"
        "extendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost\n")
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
            "-config", "ca.cnf", "-keyout", "ca.key", "-out", "ca.pem", cwd=directory)
    openssl("req", "-new", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=localhost",
            "-keyout", "server.key", "-out", "server.csr", cwd=directory)
    openssl("x509", "-req", "-in", "server.csr", "-CA", "ca.pem", "-CAkey", "ca.key",
            "-CAcreateserial", "-days", "2", "-extfile", "server.ext", "-out", "server.pem", cwd=directory)


def run(binary, prepared=None):
    hits = []
    servers = []
    with tempfile.TemporaryDirectory(prefix="fnp-network-") as temp:
        directory = Path(temp)
        if prepared is None:
            certificates(directory)
        else:
            for name in ("ca.pem", "server.pem", "server.key"):
                shutil.copyfile(prepared / name, directory / name)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(directory / "server.pem", directory / "server.key")
        targets = {}

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_):
                pass

            def do_GET(self):
                hits.append((self.server.server_port, self.path,
                             self.headers.get("Authorization") == "Basic Zml4dHVyZTpkdW1teQ=="))
                try:
                    if self.path.startswith("/redirect/"):
                        _, _, code, target = self.path.split("/")
                        self.send_response(int(code))
                        self.send_header("Location", targets[target])
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                    elif self.path.startswith("/chunked-"):
                        count = 65536 + (self.path.endswith("over"))
                        self.send_response(200)
                        self.send_header("Transfer-Encoding", "chunked")
                        self.end_headers()
                        while count:
                            chunk = b"x" * min(4096, count)
                            self.wfile.write(("%x\r\n" % len(chunk)).encode() + chunk + b"\r\n")
                            count -= len(chunk)
                        self.wfile.write(b"0\r\n\r\n")
                    else:
                        body = b"{}"
                        self.send_response(200)
                        self.send_header("Content-Length", str(len(body)))
                        self.end_headers()
                        self.wfile.write(body)
                except (BrokenPipeError, ConnectionResetError, ssl.SSLError):
                    pass  # size limit deliberately aborts a live response

        def start(tls):
            server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
            server.daemon_threads = True
            if tls:
                server.socket = context.wrap_socket(server.socket, server_side=True)
            servers.append(server)
            threading.Thread(target=server.serve_forever, daemon=True).start()
            return server.server_port

        try:
            origin = start(True)
            cross = start(True)
            http_port = start(False)
            targets.update(http=f"http://127.0.0.1:{http_port}/sink",
                           cross=f"https://localhost:{cross}/sink",
                           same=f"https://localhost:{origin}/sink")
            subprocess.run([str(Path(binary).resolve()), f"https://localhost:{origin}",
                            f"https://127.0.0.1:{origin}", str(directory / "ca.pem")],
                           check=True, timeout=120)
            assert all(port == origin for port, _, _ in hits), hits
            assert not any(path in ("/sink", "/untrusted", "/wrong-host") for _, path, _ in hits), hits
            assert sum(path.startswith("/redirect/") for _, path, _ in hits) == 12, hits
            assert any(path == "/ok" and auth for _, path, auth in hits), hits
            print("PASS: no redirect target or rejected TLS endpoint received the dummy Authorization")
        finally:
            for server in servers:
                server.shutdown()
                server.server_close()


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--prepare":
        output = Path(sys.argv[2]).resolve()
        output.mkdir(mode=0o700, parents=True, exist_ok=False)
        with tempfile.TemporaryDirectory(prefix="fnp-certs-") as temp:
            directory = Path(temp)
            certificates(directory)
            for name in ("ca.pem", "server.pem", "server.key"):
                shutil.copyfile(directory / name, output / name)
                (output / name).chmod(0o600)
        print("Prepared disposable fixture certificates:", output)
    elif len(sys.argv) == 2:
        run(sys.argv[1])
    elif len(sys.argv) == 4 and sys.argv[2] == "--cert-dir":
        run(sys.argv[1], Path(sys.argv[3]).resolve())
    else:
        raise SystemExit("usage: run_network_fixture.py BINARY [--cert-dir DIR] | --prepare DIR")
