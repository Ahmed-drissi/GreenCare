#!/usr/bin/env python3
"""Real-time plant disease detection on Raspberry Pi using JK-TK/PlantDiseaseDetection (YOLO11 NCNN) + USB camera."""

import argparse
from collections import Counter
import json
import os
import queue
import re
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import cv2
import ncnn
import numpy as np


class FrameBuffer:
    """Thread-safe holder for the latest JPEG-encoded preview frame."""

    def __init__(self) -> None:
        self._cond = threading.Condition()
        self._jpeg: bytes | None = None

    def update(self, frame: np.ndarray) -> None:
        ok, buf = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, 80])
        if not ok:
            return
        with self._cond:
            self._jpeg = buf.tobytes()
            self._cond.notify_all()

    def wait_frame(self) -> bytes | None:
        with self._cond:
            self._cond.wait(timeout=1.0)
            return self._jpeg


def start_mjpeg_server(host: str, port: int, frame_buf: FrameBuffer) -> ThreadingHTTPServer:
    """Start a lightweight MJPEG HTTP server for browser video preview."""

    class StreamHandler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            if self.path == "/":
                html = (
                    b"<!doctype html><html><head><title>Plant Disease Detection</title></head>"
                    b"<body style='margin:0;background:#111;display:flex;justify-content:center;"
                    b"align-items:center;height:100vh'>"
                    b"<img src='/stream.mjpg' style='max-width:100%;max-height:100vh'/>"
                    b"</body></html>"
                )
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(html)))
                self.end_headers()
                self.wfile.write(html)
                return

            if self.path == "/stream.mjpg":
                self.send_response(200)
                self.send_header("Age", "0")
                self.send_header("Cache-Control", "no-cache, private")
                self.send_header("Pragma", "no-cache")
                self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=frame")
                self.end_headers()
                try:
                    while True:
                        jpg = frame_buf.wait_frame()
                        if jpg is None:
                            continue
                        self.wfile.write(b"--frame\r\n")
                        self.wfile.write(b"Content-Type: image/jpeg\r\n")
                        self.wfile.write(f"Content-Length: {len(jpg)}\r\n\r\n".encode("ascii"))
                        self.wfile.write(jpg)
                        self.wfile.write(b"\r\n")
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return

            self.send_error(404)

        def log_message(self, format: str, *args: object) -> None:
            return

    server = ThreadingHTTPServer((host, port), StreamHandler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def load_ncnn_metadata(model_dir: Path, fallback_classes: Path | None) -> tuple[int, list[str]]:
    """Read imgsz and class names from Ultralytics metadata.yaml (or fallback JSON)."""
    meta_path = model_dir / "metadata.yaml"
    imgsz = 320
    names_map: dict[int, str] = {}

    if meta_path.exists():
        lines = meta_path.read_text(encoding="utf-8").splitlines()
        in_imgsz = False
        in_names = False
        for line in lines:
            if line.startswith("imgsz:"):
                in_imgsz, in_names = True, False
                continue
            if line.startswith("names:"):
                in_names, in_imgsz = True, False
                continue
            if in_imgsz:
                m = re.match(r"^\s*-\s*(\d+)\s*$", line)
                if m:
                    imgsz = int(m.group(1))
                    in_imgsz = False
                    continue
            if line and not line[0].isspace() and not line.startswith("-"):
                in_imgsz = in_names = False
                continue

            if in_names:
                m = re.match(r"^\s*(\d+)\s*:\s*(.+?)\s*$", line)
                if m:
                    names_map[int(m.group(1))] = m.group(2).strip("'\"")

    if names_map:
        return imgsz, [names_map[i] for i in range(len(names_map))]

    if fallback_classes and fallback_classes.exists():
        data = json.loads(fallback_classes.read_text(encoding="utf-8"))
        if isinstance(data, list):
            return imgsz, [str(x) for x in data]
        if isinstance(data, dict):
            return imgsz, [str(data[str(i)]) for i in range(len(data))]

    raise FileNotFoundError(f"Could not load class names from {meta_path} or {fallback_classes}")


def detect_io_blobs(param_path: Path) -> tuple[str, str]:
    """Read input and final output blob names from an NCNN .param file."""
    in_blob = "in0"
    out_blob = "out0"
    lines = [ln.strip() for ln in param_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    for ln in lines[2:]:
        parts = ln.split()
        if parts[0] == "Input":
            in_blob = parts[-1]
            break
    for ln in reversed(lines[2:]):
        parts = ln.split()
        if len(parts) >= 5:
            in_count = int(parts[2])
            out_count = int(parts[3])
            out_blob = parts[4 + in_count + out_count - 1]
            break
    return in_blob, out_blob


def decode_fourcc(fourcc_int: int) -> str:
    """Convert OpenCV integer FOURCC code to a 4-character string."""
    if fourcc_int <= 0:
        return "UNKNOWN"
    chars = [chr((fourcc_int >> (8 * i)) & 0xFF) for i in range(4)]
    return "".join(c if 32 <= ord(c) < 127 else "?" for c in chars)


def open_usb_camera(index: int, width: int, height: int) -> tuple[cv2.VideoCapture, tuple[int, int]]:
    """Open a USB UVC camera, trying MJPG first and falling back to native format (e.g. YUYV) for low-res cams."""
    attempts = [
        (cv2.CAP_V4L2, True),
        (cv2.CAP_V4L2, False),
        (cv2.CAP_ANY, False),
    ]

    for api, use_mjpg in attempts:
        cap = cv2.VideoCapture(index, api)
        if not cap.isOpened():
            cap.release()
            continue

        if use_mjpg:
            cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
        if width > 0:
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
        if height > 0:
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)

        ok, frame = cap.read()
        if ok and frame is not None:
            actual_h, actual_w = frame.shape[:2]
            prop_w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
            prop_h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
            fps = cap.get(cv2.CAP_PROP_FPS)
            fourcc = decode_fourcc(int(cap.get(cv2.CAP_PROP_FOURCC)))
            print(
                f"Camera /dev/video{index}: actual frame {actual_w}x{actual_h} "
                f"(reported {prop_w}x{prop_h} @ {fps:.1f} FPS, FOURCC={fourcc})"
            )
            return cap, (actual_w, actual_h)

        cap.release()

    raise RuntimeError(f"Could not open USB camera at /dev/video{index} or grab a frame.")


def letterbox(
    image: np.ndarray,
    new_shape: int,
    color: tuple[int, int, int] = (114, 114, 114),
) -> tuple[np.ndarray, float, tuple[int, int]]:
    """Resize and pad image to a square while preserving aspect ratio (no-op resize when scale == 1.0)."""
    h, w = image.shape[:2]
    scale = min(new_shape / h, new_shape / w)
    new_w, new_h = int(round(w * scale)), int(round(h * scale))

    if new_w == w and new_h == h:
        resized = image
    else:
        interp = cv2.INTER_AREA if scale < 1.0 else cv2.INTER_LINEAR
        resized = cv2.resize(image, (new_w, new_h), interpolation=interp)

    pad_w = (new_shape - new_w) // 2
    pad_h = (new_shape - new_h) // 2

    padded = np.full((new_shape, new_shape, 3), color, dtype=np.uint8)
    padded[pad_h : pad_h + new_h, pad_w : pad_w + new_w] = resized
    return padded, scale, (pad_w, pad_h)


def postprocess(
    output: np.ndarray,
    scale: float,
    pad: tuple[int, int],
    orig_shape: tuple[int, int],
    conf_thresh: float,
    iou_thresh: float,
) -> list[tuple[int, float, tuple[int, int, int, int]]]:
    """Decode NCNN YOLO output (4 + num_classes, num_anchors) into detections."""
    preds = output.T if output.shape[0] < output.shape[1] else output
    boxes_xywh = preds[:, :4]
    class_scores = preds[:, 4:]

    class_ids = np.argmax(class_scores, axis=1)
    scores = class_scores[np.arange(len(class_scores)), class_ids]

    mask = scores >= conf_thresh
    if not np.any(mask):
        return []

    boxes_xywh = boxes_xywh[mask]
    scores = scores[mask]
    class_ids = class_ids[mask]

    pad_w, pad_h = pad
    orig_h, orig_w = orig_shape

    cx = (boxes_xywh[:, 0] - pad_w) / scale
    cy = (boxes_xywh[:, 1] - pad_h) / scale
    bw = boxes_xywh[:, 2] / scale
    bh = boxes_xywh[:, 3] / scale

    x1 = np.clip(cx - bw / 2, 0, orig_w)
    y1 = np.clip(cy - bh / 2, 0, orig_h)
    w = np.clip(bw, 0, orig_w - x1)
    h = np.clip(bh, 0, orig_h - y1)

    nms_boxes = np.stack([x1, y1, w, h], axis=1).tolist()
    indices = cv2.dnn.NMSBoxes(nms_boxes, scores.tolist(), conf_thresh, iou_thresh)
    if len(indices) == 0:
        return []

    results = []
    for idx in np.asarray(indices).flatten():
        bx, by, bw_i, bh_i = nms_boxes[idx]
        results.append((
            int(class_ids[idx]),
            float(scores[idx]),
            (int(bx), int(by), int(bx + bw_i), int(by + bh_i)),
        ))
    return results


_DISEASE_KEYWORDS = (
    "rust",
    "blight",
    "spot",
    "mold",
    "mildew",
    "rot",
    "wilt",
    "curl",
    "virus",
    "scorch",
    "scab",
    "canker",
    "smut",
    "anthracnose",
    "streak",
    "stripe",
    "damage",
    "yellow",
    "discolor",
    "decolor",
    "charcoal",
    "pocket",
    "greening",
    "leafroll",
    "disease",
)


def is_healthy_class(name: str) -> bool:
    """Return True when a model label represents a healthy leaf rather than a disease."""
    low = name.strip().lower().replace("_", " ")
    if "healthy" in low:
        return True
    if any(kw in low for kw in _DISEASE_KEYWORDS):
        return False
    return low.endswith(" leaf")


def normalize_disease_label(name: str) -> str:
    """Normalize raw model label formatting for backend reporting."""
    return " ".join(name.replace("_", " ").split())


class DiseaseWindowBuffer:
    """Collect disease detections for N seconds, pause M seconds, and emit the modal disease."""

    def __init__(self, window_seconds: float = 5.0, pause_seconds: float = 0.5) -> None:
        self.window_seconds = max(0.5, float(window_seconds))
        self.pause_seconds = max(0.0, float(pause_seconds))
        now = time.monotonic()
        self._waiting = False
        self._phase_end = now + self.window_seconds
        self._counts: Counter[str] = Counter()
        self._score_sums: dict[str, float] = {}
        self._inference_frames = 0

    @property
    def is_waiting(self) -> bool:
        return self._waiting

    def add_frame_detections(
        self,
        detections: list[tuple[int, float, tuple[int, int, int, int]]],
        class_names: list[str],
    ) -> None:
        """Record non-healthy detections from a completed inference pass into the active window."""
        if self._waiting:
            return
        self._inference_frames += 1
        for class_id, score, _ in detections:
            if class_id >= len(class_names):
                continue
            raw_name = class_names[class_id]
            if is_healthy_class(raw_name):
                continue
            label = normalize_disease_label(raw_name)
            self._counts[label] += 1
            self._score_sums[label] = self._score_sums.get(label, 0.0) + float(score)

    def _pop_winner(self) -> tuple[str, float, int, int, int] | None:
        counts = self._counts
        score_sums = self._score_sums
        frames = self._inference_frames
        self._counts = Counter()
        self._score_sums = {}
        self._inference_frames = 0
        if not counts:
            return None
        total_hits = sum(counts.values())
        best_label = max(counts.keys(), key=lambda cls: (counts[cls], score_sums[cls] / counts[cls]))
        best_count = counts[best_label]
        avg_conf = min(1.0, max(0.0, score_sums[best_label] / best_count))
        return best_label, avg_conf, best_count, total_hits, frames

    def step(
        self,
        now: float,
        new_detections: list[tuple[int, float, tuple[int, int, int, int]]] | None,
        class_names: list[str],
    ) -> tuple[str, float, tuple[str, float, int, int, int] | None]:
        """Advance window/wait timer and return (phase, seconds_left, winning_disease_or_None)."""
        winner: tuple[str, float, int, int, int] | None = None

        if not self._waiting:
            if new_detections is not None:
                self.add_frame_detections(new_detections, class_names)
            if now >= self._phase_end:
                winner = self._pop_winner()
                if self.pause_seconds > 0:
                    self._waiting = True
                    self._phase_end = now + self.pause_seconds
                else:
                    self._phase_end = now + self.window_seconds
        else:
            if now >= self._phase_end:
                self._waiting = False
                self._phase_end = now + self.window_seconds

        phase = "WAIT" if self._waiting else "BUF"
        remaining = max(0.0, self._phase_end - now)
        return phase, remaining, winner

    def summary_suffix(self) -> str:
        """Return compact HUD summary of the current top disease in the buffer."""
        if not self._counts:
            return ""
        top_cls, top_cnt = self._counts.most_common(1)[0]
        return f" | {top_cls} ({top_cnt})"


class GreenCareBackendClient:
    """Minimal stdlib HTTP client to authenticate and post plant anomalies to GreenCare backend."""

    def __init__(
        self,
        backend_url: str,
        firebase_api_key: str,
        email: str,
        password: str,
        static_token: str = "",
        timeout: float = 8.0,
    ) -> None:
        self.backend_url = backend_url.rstrip("/")
        self.firebase_api_key = firebase_api_key.strip()
        self.email = email.strip()
        self.password = password
        self._static_token = static_token.strip()
        self.timeout = timeout
        self._token: str | None = self._static_token or None
        self._expires_at: float = float("inf") if self._static_token else 0.0

    def _post_json(self, url: str, payload: dict[str, object], headers: dict[str, str] | None = None) -> dict[str, object]:
        req_headers = {"Content-Type": "application/json", "Accept": "application/json"}
        if headers:
            req_headers.update(headers)
        data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(url, data=data, headers=req_headers, method="POST")
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}

    def _authenticate(self) -> str:
        if self._static_token:
            self._token = self._static_token
            self._expires_at = float("inf")
            return self._token

        if self.firebase_api_key and self.email and self.password:
            fb_url = (
                "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword"
                f"?key={self.firebase_api_key}"
            )
            try:
                resp = self._post_json(
                    fb_url,
                    {"email": self.email, "password": self.password, "returnSecureToken": True},
                )
                id_token = str(resp.get("idToken") or "")
                if id_token:
                    ttl = max(300, int(resp.get("expiresIn") or 3600))
                    self._token = id_token
                    self._expires_at = time.monotonic() + ttl - 120
                    return id_token
            except urllib.error.HTTPError as exc:
                err_body = exc.read().decode("utf-8", errors="replace")
                print(f"[BackendAuth] Firebase signIn failed ({exc.code}): {err_body}")
            except Exception as exc:
                print(f"[BackendAuth] Firebase signIn error: {exc}")

        if self.email and self.password:
            demo_resp = self._post_json(
                f"{self.backend_url}/admin/demo-login",
                {"email": self.email, "password": self.password},
            )
            access_token = str(demo_resp.get("access_token") or "")
            if access_token:
                self._token = access_token
                self._expires_at = time.monotonic() + 3600
                return access_token

        raise RuntimeError("No valid backend authentication token or credentials available.")

    def _get_token(self, force_refresh: bool = False) -> str:
        if not force_refresh and self._token and time.monotonic() < self._expires_at:
            return self._token
        return self._authenticate()

    def send_anomaly(self, zone_id: str, plant_id: str, anomaly_type: str, confidence: float) -> dict[str, object]:
        payload: dict[str, object] = {
            "zone_id": zone_id,
            "plant_id": plant_id,
            "anomaly_type": anomaly_type,
            "confidence": round(min(1.0, max(0.0, float(confidence))), 4),
        }
        url = f"{self.backend_url}/telemetry/anomalies"
        for attempt in range(2):
            token = self._get_token(force_refresh=(attempt == 1))
            try:
                return self._post_json(url, payload, headers={"Authorization": f"Bearer {token}"})
            except urllib.error.HTTPError as exc:
                if exc.code == 401 and attempt == 0 and not self._static_token:
                    self._token = None
                    continue
                err_body = exc.read().decode("utf-8", errors="replace")
                raise RuntimeError(f"HTTP {exc.code}: {err_body}") from exc
        raise RuntimeError("Failed to send anomaly after retry.")


class AnomalyReporter:
    """Non-blocking background worker that posts winning window detections to the backend."""

    def __init__(self, client: GreenCareBackendClient, zone_id: str, plant_id: str) -> None:
        self._client = client
        self._zone_id = zone_id
        self._plant_id = plant_id
        self._queue: queue.Queue[tuple[str, float, int, int, int] | None] = queue.Queue(maxsize=10)
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._worker, daemon=True)
        self._thread.start()

    def enqueue(self, disease: str, confidence: float, count: int, total_hits: int, frames: int) -> None:
        item = (disease, confidence, count, total_hits, frames)
        if self._queue.full():
            try:
                self._queue.get_nowait()
            except queue.Empty:
                pass
        try:
            self._queue.put_nowait(item)
        except queue.Full:
            pass

    def _worker(self) -> None:
        while not self._stop.is_set():
            try:
                item = self._queue.get(timeout=0.5)
            except queue.Empty:
                continue
            if item is None:
                break
            disease, confidence, count, total_hits, frames = item
            try:
                resp = self._client.send_anomaly(
                    zone_id=self._zone_id,
                    plant_id=self._plant_id,
                    anomaly_type=disease,
                    confidence=confidence,
                )
                alert_id = resp.get("alert_id", "ok")
                print(
                    f"[Backend] Sent anomaly '{disease}' "
                    f"({count}/{total_hits} hits across {frames} frames, conf={confidence:.2f}) "
                    f"-> {self._zone_id} ({alert_id})"
                )
            except Exception as exc:
                print(f"[Backend] Failed to send anomaly '{disease}': {exc}")

    def stop(self) -> None:
        self._stop.set()
        try:
            self._queue.put_nowait(None)
        except queue.Full:
            pass
        self._thread.join(timeout=2)


def draw_detections(
    frame: np.ndarray,
    detections: list[tuple[int, float, tuple[int, int, int, int]]],
    class_names: list[str],
    inf_fps: float,
    status_text: str = "",
) -> np.ndarray:
    """Annotate frame with bounding boxes, labels, and FPS scaled to the frame resolution."""
    h, w = frame.shape[:2]
    ui_scale = max(0.35, min(w / 640.0, 1.0))
    box_thick = 1 if w < 480 else 2
    font_scale = 0.42 * (w / 320.0) if w < 480 else 0.55
    font_scale = max(0.36, min(font_scale, 0.7))

    for class_id, score, (x1, y1, x2, y2) in detections:
        name = class_names[class_id] if class_id < len(class_names) else str(class_id)
        color = (0, 200, 0) if is_healthy_class(name) else (0, 60, 255)

        cv2.rectangle(frame, (x1, y1), (x2, y2), color, box_thick)
        label = f"{name}: {score:.2f}"
        (tw, th), _ = cv2.getTextSize(label, cv2.FONT_HERSHEY_SIMPLEX, font_scale, 1)
        y_text = max(y1 - 4, th + 4)
        cv2.rectangle(
            frame,
            (x1, max(0, y_text - th - 4)),
            (min(w - 1, x1 + tw + 4), min(h - 1, y_text + 2)),
            color,
            -1,
        )
        cv2.putText(
            frame,
            label,
            (x1 + 2, y_text - 2),
            cv2.FONT_HERSHEY_SIMPLEX,
            font_scale,
            (255, 255, 255),
            1,
            cv2.LINE_AA,
        )

    hud_scale = max(0.4, min(0.65 * ui_scale + 0.2, 0.7))
    hud_text = f"Inf: {inf_fps:.1f} FPS | {w}x{h}"
    if status_text:
        hud_text = f"{hud_text} | {status_text}"
    cv2.putText(
        frame,
        hud_text,
        (8, max(16, int(24 * ui_scale))),
        cv2.FONT_HERSHEY_SIMPLEX,
        hud_scale,
        (255, 255, 0),
        1 if w < 480 else 2,
        cv2.LINE_AA,
    )
    return frame


class AsyncYoloNCNN:
    """Runs YOLO11 NCNN object detection in a background thread (latest-frame-wins)."""

    def __init__(
        self,
        model_dir: Path,
        class_names: list[str],
        input_size: int,
        threads: int,
        conf_thresh: float,
        iou_thresh: float,
        use_fp16: bool = False,
    ) -> None:
        param_path = model_dir / "model.ncnn.param"
        bin_path = model_dir / "model.ncnn.bin"
        self.in_blob, self.out_blob = detect_io_blobs(param_path)

        self.net = ncnn.Net()
        self.net.opt.num_threads = threads
        self.net.opt.use_vulkan_compute = False
        self.net.opt.use_winograd_convolution = True
        self.net.opt.use_sgemm_convolution = True
        self.net.opt.use_fp16_packed = use_fp16
        self.net.opt.use_fp16_storage = use_fp16
        self.net.opt.use_fp16_arithmetic = use_fp16
        self.net.load_param(str(param_path))
        self.net.load_model(str(bin_path))

        self.class_names = class_names
        self.input_size = input_size
        self.conf_thresh = conf_thresh
        self.iou_thresh = iou_thresh

        self._lock = threading.Lock()
        self._latest_frame: np.ndarray | None = None
        self._detections: list[tuple[int, float, tuple[int, int, int, int]]] = []
        self._inf_fps = 0.0
        self._seq = 0
        self._stop = threading.Event()
        self._has_frame = threading.Event()
        self._thread = threading.Thread(target=self._worker, daemon=True)
        self._thread.start()

    def submit(self, frame: np.ndarray) -> None:
        with self._lock:
            self._latest_frame = frame.copy()
        self._has_frame.set()

    def get_results(self) -> tuple[list[tuple[int, float, tuple[int, int, int, int]]], float]:
        with self._lock:
            return list(self._detections), self._inf_fps

    def get_results_with_seq(self) -> tuple[list[tuple[int, float, tuple[int, int, int, int]]], float, int]:
        with self._lock:
            return list(self._detections), self._inf_fps, self._seq

    def _worker(self) -> None:
        while not self._stop.is_set():
            if not self._has_frame.wait(timeout=0.1):
                continue
            self._has_frame.clear()
            with self._lock:
                frame = self._latest_frame
            if frame is None:
                continue

            t0 = time.perf_counter()
            orig_h, orig_w = frame.shape[:2]
            padded, scale, pad = letterbox(frame, self.input_size)
            mat_in = ncnn.Mat.from_pixels(
                padded.tobytes(),
                ncnn.Mat.PixelType.PIXEL_BGR2RGB,
                self.input_size,
                self.input_size,
            )
            mat_in.substract_mean_normalize([0.0, 0.0, 0.0], [1.0 / 255.0, 1.0 / 255.0, 1.0 / 255.0])

            with self.net.create_extractor() as ex:
                ex.input(self.in_blob, mat_in)
                _, mat_out = ex.extract(self.out_blob)
                output = np.array(mat_out)

            detections = postprocess(
                output,
                scale,
                pad,
                (orig_h, orig_w),
                self.conf_thresh,
                self.iou_thresh,
            )
            fps = 1.0 / max(time.perf_counter() - t0, 1e-6)

            with self._lock:
                self._detections = detections
                self._inf_fps = fps
                self._seq += 1

            if detections:
                summary = ", ".join(
                    f"{self.class_names[cid]} ({score:.2f})"
                    for cid, score, _ in detections
                    if cid < len(self.class_names)
                )
                print(f"[{fps:.1f} FPS | {orig_w}x{orig_h}] {summary}")

    def stop(self) -> None:
        self._stop.set()
        self._thread.join(timeout=2)


def main() -> None:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(
        description="Plant disease detection on Raspberry Pi (JK-TK/PlantDiseaseDetection NCNN + USB Camera)"
    )
    parser.add_argument("--model-dir", type=Path, default=base_dir / "PlantDiseaseDetection_ncnn_model")
    parser.add_argument("--classes", type=Path, default=base_dir / "class_names.json")
    parser.add_argument("--camera", type=int, default=0, help="USB camera index (/dev/videoN)")
    parser.add_argument("--width", type=int, default=320, help="Requested camera width (0 = camera native)")
    parser.add_argument("--height", type=int, default=240, help="Requested camera height (0 = camera native)")
    parser.add_argument("--conf", type=float, default=0.25, help="Confidence threshold")
    parser.add_argument("--iou", type=float, default=0.45, help="NMS IoU threshold")
    parser.add_argument("--threads", type=int, default=os.cpu_count() or 4, help="NCNN CPU threads")
    parser.add_argument("--fp16", action="store_true", help="Enable NCNN FP16 execution (recommended on Pi 5)")
    parser.add_argument("--display-scale", type=int, default=1, help="Upscale annotated preview N times (e.g. 2 for 320x240)")
    parser.add_argument("--port", type=int, default=8080, help="MJPEG preview HTTP port (0 to disable)")
    parser.add_argument("--headless", action="store_true", help="Disable local GUI preview window")
    parser.add_argument(
        "--buffer-seconds",
        type=float,
        default=5.0,
        help="Detection accumulation buffer duration in seconds before selecting modal disease",
    )
    parser.add_argument(
        "--pause-seconds",
        type=float,
        default=0.5,
        help="Wait timeout in seconds between consecutive detection buffers",
    )
    parser.add_argument(
        "--backend-url",
        type=str,
        default=os.environ.get("GREENCARE_BACKEND_URL", "http://192.168.100.190:8000/api/v1"),
        help="GreenCare FastAPI base URL (set empty string or --no-backend to disable uploads)",
    )
    parser.add_argument("--no-backend", action="store_true", help="Disable posting anomalies to backend")
    parser.add_argument(
        "--zone-id",
        type=str,
        default=os.environ.get("GREENCARE_ZONE_ID", "zone_1"),
        help="Greenhouse zone ID reported with anomalies",
    )
    parser.add_argument(
        "--plant-id",
        type=str,
        default=os.environ.get("GREENCARE_PLANT_ID", "pi_cam_01"),
        help="Plant/camera ID reported with anomalies",
    )
    parser.add_argument(
        "--firebase-api-key",
        type=str,
        default=os.environ.get("GREENCARE_FIREBASE_API_KEY", "AIzaSyDJ0-JkI88EX9wI6mAzJ9ujdFbPrPg12cY"),
        help="Firebase Web API key used to obtain an ID token",
    )
    parser.add_argument(
        "--email",
        type=str,
        default=os.environ.get("GREENCARE_EMAIL", "esp32@greencare.com"),
        help="Firebase Auth / demo-login email for backend authentication",
    )
    parser.add_argument(
        "--password",
        type=str,
        default=os.environ.get("GREENCARE_PASSWORD", "esp32greencare"),
        help="Firebase Auth / demo-login password for backend authentication",
    )
    parser.add_argument(
        "--token",
        type=str,
        default=os.environ.get("GREENCARE_TOKEN", ""),
        help="Optional static Bearer token overriding email/password login",
    )
    args = parser.parse_args()

    input_size, class_names = load_ncnn_metadata(args.model_dir, args.classes)
    detector = AsyncYoloNCNN(
        model_dir=args.model_dir,
        class_names=class_names,
        input_size=input_size,
        threads=args.threads,
        conf_thresh=args.conf,
        iou_thresh=args.iou,
        use_fp16=args.fp16,
    )

    cap, (cam_w, cam_h) = open_usb_camera(args.camera, args.width, args.height)
    has_display = bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))
    show_gui = not args.headless and has_display

    frame_buf = FrameBuffer()
    server = None
    if args.port > 0:
        server = start_mjpeg_server("0.0.0.0", args.port, frame_buf)
        print(f"Live video preview stream: http://<PI_IP>:{args.port}/")

    reporter: AnomalyReporter | None = None
    if not args.no_backend and args.backend_url.strip():
        backend_client = GreenCareBackendClient(
            backend_url=args.backend_url,
            firebase_api_key=args.firebase_api_key,
            email=args.email,
            password=args.password,
            static_token=args.token,
        )
        reporter = AnomalyReporter(backend_client, zone_id=args.zone_id, plant_id=args.plant_id)
        print(
            f"Backend reporting enabled -> {args.backend_url.rstrip('/')}/telemetry/anomalies "
            f"(zone={args.zone_id}, plant={args.plant_id}, buffer={args.buffer_seconds:.1f}s, "
            f"wait={args.pause_seconds:.1f}s)"
        )
    else:
        print(
            f"Backend reporting disabled (buffer={args.buffer_seconds:.1f}s, wait={args.pause_seconds:.1f}s)"
        )

    window_buf = DiseaseWindowBuffer(
        window_seconds=args.buffer_seconds,
        pause_seconds=args.pause_seconds,
    )
    last_buffered_seq = 0

    print(
        f"Running {args.model_dir.name} (imgsz={input_size}, {len(class_names)} classes) "
        f"on /dev/video{args.camera} ({cam_w}x{cam_h}, threads={args.threads}, gui={show_gui})"
    )

    try:
        while True:
            ok, frame = cap.read()
            if not ok or frame is None:
                print("Failed to grab frame from USB camera.")
                time.sleep(0.05)
                continue

            if not window_buf.is_waiting:
                detector.submit(frame)
            detections, inf_fps, det_seq = detector.get_results_with_seq()

            new_dets = detections if det_seq > last_buffered_seq else None
            if det_seq > last_buffered_seq:
                last_buffered_seq = det_seq

            phase, remaining, winner = window_buf.step(time.monotonic(), new_dets, class_names)
            if winner is not None:
                disease, avg_conf, best_cnt, total_hits, n_frames = winner
                print(
                    f"[Window {args.buffer_seconds:.1f}s] Most frequent disease: {disease} "
                    f"({best_cnt}/{total_hits} hits, {n_frames} frames, avg_conf={avg_conf:.2f})"
                )
                if reporter is not None:
                    reporter.enqueue(disease, avg_conf, best_cnt, total_hits, n_frames)

            hud_status = f"{phase} {remaining:.1f}s{window_buf.summary_suffix()}"
            shown_dets = [] if window_buf.is_waiting else detections
            annotated = draw_detections(frame, shown_dets, class_names, inf_fps, status_text=hud_status)
            if args.display_scale > 1:
                annotated = cv2.resize(
                    annotated,
                    (annotated.shape[1] * args.display_scale, annotated.shape[0] * args.display_scale),
                    interpolation=cv2.INTER_NEAREST,
                )

            if server is not None:
                frame_buf.update(annotated)

            if show_gui:
                try:
                    cv2.imshow("Plant Disease Detection (Pi NCNN)", annotated)
                    if cv2.waitKey(1) & 0xFF in (ord("q"), 27):
                        break
                except cv2.error:
                    print("OpenCV GUI unavailable (headless build); continuing with MJPEG stream.")
                    show_gui = False
    except KeyboardInterrupt:
        pass
    finally:
        if reporter is not None:
            reporter.stop()
        detector.stop()
        if server is not None:
            server.shutdown()
        cap.release()
        if show_gui:
            cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
