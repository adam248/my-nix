#!/usr/bin/env python3
"""Logging reverse proxy for the local Ollama server.

Listens on the public Ollama port and forwards to the localhost-only
backend. Every request and response is written under the audit directory:
metadata, headers, and raw bodies, including streamed chat output.
"""

from __future__ import annotations

import argparse
import json
import os
import socket
import sys
import threading
import time
import traceback
import uuid
from datetime import datetime, timezone
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Iterable
from urllib.parse import urlsplit

HOP_BY_HOP = {
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
    "host",
    "content-length",
}

INDEX_LOCK = threading.Lock()


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def iso(ts: datetime) -> str:
    return ts.isoformat().replace("+00:00", "Z")


def header_map(headers: Iterable[tuple[str, str]]) -> dict[str, str]:
    out: dict[str, str] = {}
    for key, value in headers:
        if key in out:
            out[key] = f"{out[key]}, {value}"
        else:
            out[key] = value
    return out


def write_bytes(path: Path, data: bytes) -> None:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o640)
    with os.fdopen(fd, "wb") as handle:
        handle.write(data)
        handle.flush()


def write_json(path: Path, payload: object) -> None:
    write_bytes(path, (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode())


def append_index(index_path: Path, record: dict) -> None:
    line = json.dumps(record, sort_keys=True) + "\n"
    with INDEX_LOCK:
        fd = os.open(index_path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o640)
        with os.fdopen(fd, "a", encoding="utf-8") as handle:
            handle.write(line)
            handle.flush()
            os.fsync(handle.fileno())


def read_request_body(handler: BaseHTTPRequestHandler) -> bytes:
    encoding = handler.headers.get("Transfer-Encoding", "")
    if "chunked" in encoding.lower():
        chunks: list[bytes] = []
        while True:
            line = handler.rfile.readline()
            if not line:
                break
            size_token = line.split(b";", 1)[0].strip()
            size = int(size_token, 16)
            if size == 0:
                while True:
                    trailer = handler.rfile.readline()
                    if trailer in (b"\r\n", b"\n", b""):
                        break
                break
            chunks.append(handler.rfile.read(size))
            handler.rfile.read(2)
        return b"".join(chunks)

    length_header = handler.headers.get("Content-Length")
    if not length_header:
        return b""
    length = int(length_header)
    if length <= 0:
        return b""
    return handler.rfile.read(length)


class AuditProxy(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    upstream_host = "127.0.0.1"
    upstream_port = 11435
    audit_dir = Path("/data/llm/ollama/audit")
    timeout_s = 3600

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def setup(self) -> None:
        super().setup()
        try:
            self.connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:
            pass

    def do_GET(self) -> None:
        self._proxy()

    def do_POST(self) -> None:
        self._proxy()

    def do_PUT(self) -> None:
        self._proxy()

    def do_PATCH(self) -> None:
        self._proxy()

    def do_DELETE(self) -> None:
        self._proxy()

    def do_HEAD(self) -> None:
        self._proxy()

    def do_OPTIONS(self) -> None:
        self._proxy()

    def _client_ip(self) -> str:
        host, _port = self.client_address[:2]
        if host.startswith("::ffff:"):
            return host.split("::ffff:", 1)[1]
        return host

    def _proxy(self) -> None:
        started = utc_now()
        started_mono = time.monotonic()
        request_id = f"{started.strftime('%Y%m%dT%H%M%S.%fZ')}_{uuid.uuid4().hex[:10]}"
        day_dir = self.audit_dir / started.strftime("%Y/%m/%d")
        req_dir = day_dir / request_id

        request_body = b""
        response_status = 502
        response_reason = "Bad Gateway"
        response_headers: list[tuple[str, str]] = []
        response_bytes = 0
        error_text = None
        client_disconnected = False

        try:
            request_body = read_request_body(self)
            conn = HTTPConnection(
                self.upstream_host, self.upstream_port, timeout=self.timeout_s
            )
            try:
                forward_headers = {
                    key: value
                    for key, value in self.headers.items()
                    if key.lower() not in HOP_BY_HOP
                }
                forward_headers["Host"] = f"{self.upstream_host}:{self.upstream_port}"
                forward_headers["Connection"] = "close"
                # Start Ollama first so HDD audit writes overlap model work.
                conn.request(
                    self.command,
                    self.path,
                    body=request_body if request_body else None,
                    headers=forward_headers,
                )
                req_dir.mkdir(parents=True, exist_ok=False)
                os.chmod(req_dir, 0o750)
                write_bytes(req_dir / "request.body", request_body)
                write_json(
                    req_dir / "request.headers.json",
                    {
                        "client_ip": self._client_ip(),
                        "method": self.command,
                        "path": self.path,
                        "http_version": self.request_version,
                        "headers": header_map(self.headers.items()),
                    },
                )
                write_json(
                    req_dir / "meta.json",
                    {
                        "id": request_id,
                        "started_at": iso(started),
                        "client_ip": self._client_ip(),
                        "method": self.command,
                        "path": self.path,
                        "request_bytes": len(request_body),
                        "state": "started",
                    },
                )
                upstream = conn.getresponse()
                response_status = upstream.status
                response_reason = upstream.reason
                response_headers = list(upstream.getheaders())

                self.send_response(response_status, response_reason)
                for key, value in response_headers:
                    if key.lower() in HOP_BY_HOP:
                        continue
                    self.send_header(key, value)
                send_body = self.command != "HEAD"
                if send_body:
                    self.send_header("Transfer-Encoding", "chunked")
                self.send_header("Connection", "close")
                self.end_headers()

                response_buf = bytearray()
                # read() waits to fill the buffer; read1() forwards tokens as they arrive.
                while True:
                    chunk = upstream.read1(8192)
                    if not chunk:
                        break
                    response_bytes += len(chunk)
                    response_buf.extend(chunk)
                    if send_body and not client_disconnected:
                        try:
                            self.wfile.write(b"%X\r\n" % len(chunk))
                            self.wfile.write(chunk)
                            self.wfile.write(b"\r\n")
                            self.wfile.flush()
                        except (BrokenPipeError, ConnectionResetError):
                            client_disconnected = True
                            # Keep draining upstream so the saved body is complete.

                if send_body and not client_disconnected:
                    try:
                        self.wfile.write(b"0\r\n\r\n")
                        self.wfile.flush()
                    except (BrokenPipeError, ConnectionResetError):
                        client_disconnected = True

                write_json(
                    req_dir / "response.headers.json",
                    {
                        "status": response_status,
                        "reason": response_reason,
                        "headers": header_map(response_headers),
                    },
                )
                write_bytes(req_dir / "response.body", bytes(response_buf))
            finally:
                conn.close()
        except Exception as exc:  # noqa: BLE001 - audit must record proxy failures
            error_text = f"{type(exc).__name__}: {exc}"
            try:
                req_dir.mkdir(parents=True, exist_ok=True)
                os.chmod(req_dir, 0o750)
                write_bytes(req_dir / "error.txt", traceback.format_exc().encode())
            except OSError:
                pass
            if not self.wfile.closed:
                try:
                    body = b'{"error":"ollama audit proxy upstream failure"}\n'
                    self.send_response(502, "Bad Gateway")
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(body)))
                    self.send_header("Connection", "close")
                    self.end_headers()
                    self.wfile.write(body)
                    response_status = 502
                    response_reason = "Bad Gateway"
                    response_bytes = len(body)
                    write_bytes(req_dir / "response.body", body)
                except Exception:
                    pass

        finished = utc_now()
        meta = {
            "id": request_id,
            "started_at": iso(started),
            "finished_at": iso(finished),
            "duration_ms": int((time.monotonic() - started_mono) * 1000),
            "client_ip": self._client_ip(),
            "method": self.command,
            "path": urlsplit(self.path).path,
            "query": urlsplit(self.path).query,
            "request_bytes": len(request_body),
            "response_status": response_status,
            "response_reason": response_reason,
            "response_bytes": response_bytes,
            "client_disconnected": client_disconnected,
            "error": error_text,
            "state": "complete" if error_text is None else "error",
            "dir": str(req_dir),
        }
        try:
            req_dir.mkdir(parents=True, exist_ok=True)
            os.chmod(req_dir, 0o750)
            write_json(req_dir / "meta.json", meta)
        except OSError:
            pass
        append_index(self.audit_dir / "index.jsonl", meta)
        self.close_connection = True


class DualStackServer(ThreadingHTTPServer):
    address_family = socket.AF_INET6
    daemon_threads = True
    allow_reuse_address = True

    def server_bind(self) -> None:
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen-host", default="::")
    parser.add_argument("--listen-port", type=int, default=11434)
    parser.add_argument("--upstream-host", default="127.0.0.1")
    parser.add_argument("--upstream-port", type=int, default=11435)
    parser.add_argument("--audit-dir", default="/data/llm/ollama/audit")
    args = parser.parse_args()

    audit_dir = Path(args.audit_dir)
    audit_dir.mkdir(parents=True, exist_ok=True)

    AuditProxy.upstream_host = args.upstream_host
    AuditProxy.upstream_port = args.upstream_port
    AuditProxy.audit_dir = audit_dir

    server = DualStackServer((args.listen_host, args.listen_port), AuditProxy)
    print(
        f"ollama audit proxy listening on [{args.listen_host}]:{args.listen_port} "
        f"-> {args.upstream_host}:{args.upstream_port} logs={audit_dir}",
        flush=True,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
