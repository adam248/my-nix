#!/usr/bin/env python3
"""Tiny chat UI for the local Ollama server."""

from __future__ import annotations

import argparse
import http.client
import json
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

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


def _read_text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return None


def _read_int(path: Path) -> int | None:
    text = _read_text(path)
    if text is None:
        return None
    try:
        return int(text)
    except ValueError:
        return None


def _meminfo() -> dict[str, int]:
    values: dict[str, int] = {}
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            key, raw = line.split(":", 1)
            values[key] = int(raw.strip().split()[0]) * 1024
    except (OSError, ValueError, IndexError):
        return {}
    total = values.get("MemTotal", 0)
    available = values.get("MemAvailable", 0)
    used = max(total - available, 0)
    swap_total = values.get("SwapTotal", 0)
    swap_free = values.get("SwapFree", 0)
    return {
        "total_bytes": total,
        "available_bytes": available,
        "used_bytes": used,
        "swap_total_bytes": swap_total,
        "swap_used_bytes": max(swap_total - swap_free, 0),
    }


def _cpu_times() -> tuple[int, int] | None:
    try:
        parts = Path("/proc/stat").read_text(encoding="utf-8").splitlines()[0].split()
        nums = [int(x) for x in parts[1:]]
    except (OSError, ValueError, IndexError):
        return None
    idle = nums[3] + (nums[4] if len(nums) > 4 else 0)
    return idle, sum(nums)


def _expert_fields(model_info: dict[str, object]) -> dict[str, object]:
    expert_count = None
    expert_used = None
    shared_experts = False
    for key, value in model_info.items():
        lower = key.lower()
        if lower.endswith(".expert_count") or lower.endswith(".expert_count_kv"):
            if lower.endswith(".expert_count"):
                expert_count = value
        elif lower.endswith(".expert_used_count"):
            expert_used = value
        elif "expert_shared" in lower:
            shared_experts = True
    family = str(model_info.get("general.architecture") or "")
    moe = bool(expert_count) or family.lower().endswith("moe") or "moe" in family.lower()
    return {
        "moe": moe,
        "expert_count": expert_count,
        "expert_used_count": expert_used,
        "shared_experts": shared_experts,
    }


def _summarize_show(name: str, payload: dict[str, object], size_bytes: int | None = None) -> dict[str, object]:
    details = payload.get("details") if isinstance(payload.get("details"), dict) else {}
    info = payload.get("model_info") if isinstance(payload.get("model_info"), dict) else {}
    experts = _expert_fields(info)
    architecture = info.get("general.architecture") or details.get("family")
    return {
        "name": name,
        "family": details.get("family"),
        "architecture": architecture,
        "parameter_size": details.get("parameter_size"),
        "parameter_count": info.get("general.parameter_count"),
        "quantization": details.get("quantization_level"),
        "context_length": info.get(f"{architecture}.context_length") if architecture else details.get("context_length"),
        "size_bytes": size_bytes,
        "capabilities": payload.get("capabilities") or [],
        **experts,
    }


def _gpu() -> dict[str, object] | None:
    best: dict[str, object] | None = None
    drm = Path("/sys/class/drm")
    if not drm.exists():
        return None
    for card in sorted(drm.glob("card[0-9]*")):
        device = card / "device"
        vram_total = _read_int(device / "mem_info_vram_total")
        if not vram_total:
            continue
        hwmon_temp = None
        hwmon_power = None
        hwmon_dir = device / "hwmon"
        if hwmon_dir.exists():
            for hwmon in sorted(hwmon_dir.glob("hwmon*")):
                temp = _read_int(hwmon / "temp1_input")
                power = _read_int(hwmon / "power1_average")
                if power is None:
                    power = _read_int(hwmon / "power1_input")
                if temp is not None:
                    hwmon_temp = temp / 1000
                if power is not None:
                    hwmon_power = power / 1_000_000
                break
        info = {
            "card": card.name,
            "busy_percent": _read_int(device / "gpu_busy_percent"),
            "vram_used_bytes": _read_int(device / "mem_info_vram_used") or 0,
            "vram_total_bytes": vram_total,
            "temp_c": hwmon_temp,
            "power_w": hwmon_power,
        }
        if best is None or vram_total > int(best["vram_total_bytes"]):
            best = info
    return best


class ChatHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    ui_html = b""
    ollama_host = "127.0.0.1"
    ollama_port = 11434
    ollama_meta_port = 11435
    cpu_lock = threading.Lock()
    last_cpu: tuple[int, int] | None = None
    metrics_lock = threading.Lock()
    metrics_cache: dict[str, object] | None = None
    metrics_cached_at = 0.0

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def setup(self) -> None:
        super().setup()
        try:
            self.connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:
            pass

    def do_GET(self) -> None:
        path = urlsplit(self.path).path
        if path in ("/", "/index.html"):
            self._send_bytes(200, "text/html; charset=utf-8", self.ui_html)
            return
        if path == "/api/tags":
            self._proxy("GET", "/api/tags", b"", port=self.ollama_meta_port)
            return
        if path == "/api/ps":
            self._proxy("GET", "/api/ps", b"", port=self.ollama_meta_port)
            return
        if path == "/api/metrics":
            self._send_bytes(200, "application/json", json.dumps(self._metrics()).encode())
            return
        if path == "/api/modelinfo":
            query = parse_qs(urlsplit(self.path).query)
            name = (query.get("name") or [""])[0]
            try:
                payload = self._model_infos(name or None)
            except Exception as exc:  # noqa: BLE001 - UI needs a readable failure
                self._send_bytes(
                    502,
                    "application/json",
                    json.dumps({"error": f"{type(exc).__name__}: {exc}"}).encode(),
                )
                return
            self._send_bytes(200, "application/json", json.dumps(payload).encode())
            return
        self._send_bytes(404, "text/plain; charset=utf-8", b"not found\n")

    def do_POST(self) -> None:
        path = urlsplit(self.path).path
        if path not in ("/api/chat", "/api/generate"):
            self._send_bytes(404, "text/plain; charset=utf-8", b"not found\n")
            return
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length > 0 else b""
        self._proxy("POST", path, body)

    def _cpu_percent(self) -> float | None:
        sample = _cpu_times()
        if sample is None:
            return None
        with ChatHandler.cpu_lock:
            previous = ChatHandler.last_cpu
            ChatHandler.last_cpu = sample
        if previous is None:
            time.sleep(0.05)
            second = _cpu_times()
            if second is None:
                return None
            previous, sample = sample, second
            with ChatHandler.cpu_lock:
                ChatHandler.last_cpu = sample
        idle_delta = sample[0] - previous[0]
        total_delta = sample[1] - previous[1]
        if total_delta <= 0:
            return None
        return max(0.0, min(100.0, (1 - idle_delta / total_delta) * 100))

    def _ollama_json(self, method: str, path: str, body: bytes | None = None, timeout: int = 30) -> dict[str, object]:
        conn = http.client.HTTPConnection(self.ollama_host, self.ollama_meta_port, timeout=timeout)
        try:
            headers = {"Host": f"{self.ollama_host}:{self.ollama_meta_port}", "Connection": "close"}
            if body is not None:
                headers["Content-Type"] = "application/json"
            conn.request(method, path, body=body, headers=headers)
            response = conn.getresponse()
            payload = json.loads(response.read().decode() or "{}")
            if response.status >= 400:
                raise RuntimeError(payload.get("error") or f"Ollama {path} failed ({response.status})")
            return payload if isinstance(payload, dict) else {}
        finally:
            conn.close()

    def _model_infos(self, name: str | None = None) -> dict[str, object]:
        tags = self._ollama_json("GET", "/api/tags", timeout=10)
        models = tags.get("models") if isinstance(tags.get("models"), list) else []
        sizes = {
            str(item.get("name") or item.get("model")): item.get("size")
            for item in models
            if isinstance(item, dict)
        }
        names = [name] if name else [str(item.get("name") or item.get("model")) for item in models if isinstance(item, dict)]
        infos = []
        for model_name in names:
            if not model_name:
                continue
            show = self._ollama_json(
                "POST",
                "/api/show",
                json.dumps({"name": model_name}).encode(),
                timeout=30,
            )
            infos.append(_summarize_show(model_name, show, sizes.get(model_name)))
        if name:
            if not infos:
                raise RuntimeError("model not found")
            return infos[0]
        return {"models": infos}

    def _ollama_ps(self) -> list[dict[str, object]]:
        conn = http.client.HTTPConnection(self.ollama_host, self.ollama_meta_port, timeout=2)
        try:
            conn.request("GET", "/api/ps")
            response = conn.getresponse()
            payload = json.loads(response.read().decode() or "{}")
            models = payload.get("models") or []
            return models if isinstance(models, list) else []
        except Exception:
            return []
        finally:
            conn.close()

    def _metrics(self) -> dict[str, object]:
        now = time.monotonic()
        with ChatHandler.metrics_lock:
            if (
                ChatHandler.metrics_cache is not None
                and now - ChatHandler.metrics_cached_at < 0.8
            ):
                return ChatHandler.metrics_cache
        loaded = []
        for model in self._ollama_ps():
            loaded.append(
                {
                    "name": model.get("name") or model.get("model"),
                    "size_bytes": model.get("size") or 0,
                    "vram_bytes": model.get("size_vram") or 0,
                }
            )
        payload = {
            "cpu_percent": self._cpu_percent(),
            "memory": _meminfo(),
            "gpu": _gpu(),
            "loaded_models": loaded,
        }
        with ChatHandler.metrics_lock:
            ChatHandler.metrics_cache = payload
            ChatHandler.metrics_cached_at = time.monotonic()
        return payload

    def _send_bytes(self, status: int, content_type: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def _proxy(self, method: str, path: str, body: bytes, port: int | None = None) -> None:
        upstream_port = self.ollama_port if port is None else port
        conn = http.client.HTTPConnection(self.ollama_host, upstream_port, timeout=3600)
        try:
            headers = {"Host": f"{self.ollama_host}:{upstream_port}", "Connection": "close"}
            if body:
                headers["Content-Type"] = self.headers.get("Content-Type", "application/json")
            conn.request(method, path, body=body or None, headers=headers)
            upstream = conn.getresponse()
            self.send_response(upstream.status, upstream.reason)
            for key, value in upstream.getheaders():
                if key.lower() in HOP_BY_HOP:
                    continue
                self.send_header(key, value)
            self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            # read() waits to fill the buffer; read1() returns each token as Ollama writes it.
            client_gone = False
            while True:
                chunk = upstream.read1(8192)
                if not chunk:
                    break
                try:
                    self.wfile.write(b"%X\r\n" % len(chunk))
                    self.wfile.write(chunk)
                    self.wfile.write(b"\r\n")
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    client_gone = True
                    break
            if not client_gone:
                self.wfile.write(b"0\r\n\r\n")
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:  # noqa: BLE001 - UI needs a readable failure
            message = f'{{"error":"{type(exc).__name__}: {exc}"}}\n'.encode()
            if not self.wfile.closed:
                try:
                    self._send_bytes(502, "application/json", message)
                except Exception:
                    pass
        finally:
            conn.close()
            self.close_connection = True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen-host", default="0.0.0.0")
    parser.add_argument("--listen-port", type=int, default=11480)
    parser.add_argument("--ollama-host", default="127.0.0.1")
    parser.add_argument("--ollama-port", type=int, default=11434)
    parser.add_argument("--ollama-meta-port", type=int, default=11435)
    parser.add_argument("--ui", required=True)
    args = parser.parse_args()

    ChatHandler.ui_html = Path(args.ui).read_bytes()
    ChatHandler.ollama_host = args.ollama_host
    ChatHandler.ollama_port = args.ollama_port
    ChatHandler.ollama_meta_port = args.ollama_meta_port

    server = ThreadingHTTPServer((args.listen_host, args.listen_port), ChatHandler)
    print(
        f"ollama chat UI http://{args.listen_host}:{args.listen_port} "
        f"-> {args.ollama_host}:{args.ollama_port} "
        f"(meta {args.ollama_host}:{args.ollama_meta_port})",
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
