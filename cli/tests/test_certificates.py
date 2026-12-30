"""The CLI only talks to an https server whose certificate it can check."""
import datetime
import ipaddress
import os
import ssl
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
import requests
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

PROJECT_ROOT = Path(__file__).resolve().parents[2]
BACKEND = "http://localhost:8080"


def _write_certificate(folder: Path) -> tuple[Path, Path]:
    """A certificate for 127.0.0.1 that no authority has signed."""
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Trako test")])
    now = datetime.datetime.now(datetime.timezone.utc)
    certificate = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=1))
        .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )
    certificate_file, key_file = folder / "certificate.pem", folder / "key.pem"
    certificate_file.write_bytes(certificate.public_bytes(serialization.Encoding.PEM))
    key_file.write_bytes(key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    return certificate_file, key_file


class _ToBackend(BaseHTTPRequestHandler):
    """Passes requests on to the backend, as a reverse proxy does."""

    def do_POST(self):
        self.server.paths.append(self.path)
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        reply = requests.post(f"{BACKEND}{self.path}", data=body, timeout=10,
                              headers={"Content-Type": self.headers["Content-Type"]})
        self.send_response(reply.status_code)
        self.send_header("Content-Type", reply.headers["Content-Type"])
        self.send_header("Content-Length", str(len(reply.content)))
        self.end_headers()
        self.wfile.write(reply.content)

    def log_message(self, *args):
        pass


@pytest.fixture
def https_server(tmp_path):
    certificate_file, key_file = _write_certificate(tmp_path)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certificate_file, key_file)
    server = ThreadingHTTPServer(("127.0.0.1", 0), _ToBackend)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    server.paths = []
    server.certificate_file = certificate_file
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield server
    server.shutdown()
    server.server_close()


def _login(server, home: Path, **env: str) -> tuple[int, str]:
    env = {**os.environ, "HOME": str(home), "USERPROFILE": str(home), "PYTHONIOENCODING": "utf-8",
           "TRACKO_PROFILE": "default", **env}
    for args in (
        ["config", "set", "--base-url", f"https://127.0.0.1:{server.server_port}"],
        ["auth", "login", "--username", "user@example.com", "--password", "password"],
    ):
        result = subprocess.run([sys.executable, "-m", "cli", *args], cwd=PROJECT_ROOT, env=env, timeout=60,
                                stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8")
    print(result.stdout, result.stderr)
    return result.returncode, " ".join(result.stdout.split())


def test_password_is_not_sent_to_a_server_with_an_unknown_certificate(https_server, tmp_path):
    code, output = _login(https_server, tmp_path)

    assert https_server.paths == []
    assert code == 1
    assert "certificate" in output
    assert "SSL_CERT_FILE" in output


def test_own_certificate_can_be_trusted(https_server, tmp_path):
    code, _ = _login(https_server, tmp_path, SSL_CERT_FILE=str(https_server.certificate_file))

    assert code == 0
    assert https_server.paths == ["/api/login"]
