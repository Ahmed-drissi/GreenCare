#!/usr/bin/env python3
"""Real-time plant disease detection on PC using NCNN and the built-in laptop webcam."""

import argparse
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

import cv2
import ncnn
import numpy as np


class CameraStream:
    """Unified camera reader: tries OpenCV first, then ffmpeg V4L2, then GStreamer PipeWire."""

    def __init__(self, index: int, width: int, height: int) -> None:
        self.width = width
        self.height = height
        self._cap: cv2.VideoCapture | None = None
        self._proc: subprocess.Popen[bytes] | None = None
        self._frame_bytes = width * height * 3

        for api in (cv2.CAP_V4L2, cv2.CAP_ANY):
            cap = cv2.VideoCapture(index, api)
            if cap.isOpened():
                cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
                cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
                ok, _ = cap.read()
                if ok:
                    self._cap = cap
                    return
            cap.release()

        device = f"/dev/video{index}"
        if shutil.which("ffmpeg"):
            cmd = [
                "ffmpeg",
                "-hide_banner",
                "-loglevel",
                "error",
                "-f",
                "v4l2",
                "-input_format",
                "mjpeg",
                "-video_size",
                f"{width}x{height}",
                "-i",
                device,
                "-f",
                "rawvideo",
                "-pix_fmt",
                "bgr24",
                "-",
            ]
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            time.sleep(0.4)
            if proc.poll() is None:
                self._proc = proc
                print(f"Using ffmpeg V4L2 fallback on {device}")
                return
            proc.kill()

        if shutil.which("gst-launch-1.0"):
            cmd = [
                "gst-launch-1.0",
                "-q",
                "pipewiresrc",
                "!",
                "videoconvert",
                "!",
                "videoscale",
                "!",
                f"video/x-raw,format=BGR,width={width},height={height}",
                "!",
                "fdsink",
                "fd=1",
            ]
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            time.sleep(0.4)
            if proc.poll() is None:
                self._proc = proc
                print("Using GStreamer PipeWire fallback")
                return
            proc.kill()

        raise RuntimeError(
            f"Could not open camera {device} via OpenCV, ffmpeg, or PipeWire."
        )

    def read(self) -> tuple[bool, np.ndarray | None]:
        if self._cap is not None:
            return self._cap.read()

        if self._proc is not None and self._proc.stdout is not None:
            raw = self._proc.stdout.read(self._frame_bytes)
            if len(raw) != self._frame_bytes:
                return False, None
            frame = np.frombuffer(raw, dtype=np.uint8).reshape((self.height, self.width, 3)).copy()
            return True, frame

        return False, None

    def release(self) -> None:
        if self._cap is not None:
            self._cap.release()
        if self._proc is not None:
            self._proc.terminate()
            try:
                self._proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self._proc.kill()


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
        return imgsz, [data[str(i)] for i in range(len(data))]

    raise FileNotFoundError(f"Could not load class names from {meta_path} or {fallback_classes}")


def letterbox(
    image: np.ndarray,
    new_shape: int,
    color: tuple[int, int, int] = (114, 114, 114),
) -> tuple[np.ndarray, float, tuple[int, int]]:
    """Resize and pad image to a square while preserving aspect ratio."""
    h, w = image.shape[:2]
    scale = min(new_shape / h, new_shape / w)
    new_w, new_h = int(round(w * scale)), int(round(h * scale))

    resized = cv2.resize(image, (new_w, new_h), interpolation=cv2.INTER_LINEAR)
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


def draw_detections(
    frame: np.ndarray,
    detections: list[tuple[int, float, tuple[int, int, int, int]]],
    class_names: list[str],
    fps: float,
) -> np.ndarray:
    """Annotate frame with bounding boxes, labels, and FPS."""
    for class_id, score, (x1, y1, x2, y2) in detections:
        name = class_names[class_id] if class_id < len(class_names) else str(class_id)
        is_healthy = "healthy" in name.lower()
        color = (0, 200, 0) if is_healthy else (0, 60, 255)

        cv2.rectangle(frame, (x1, y1), (x2, y2), color, 2)
        label = f"{name}: {score:.2f}"
        (tw, th), _ = cv2.getTextSize(label, cv2.FONT_HERSHEY_SIMPLEX, 0.55, 1)
        y_text = max(y1 - 6, th + 4)
        cv2.rectangle(frame, (x1, y_text - th - 4), (x1 + tw + 4, y_text + 2), color, -1)
        cv2.putText(
            frame,
            label,
            (x1 + 2, y_text - 2),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.55,
            (255, 255, 255),
            1,
            cv2.LINE_AA,
        )

    cv2.putText(
        frame,
        f"FPS: {fps:.1f}  (Press 'q' or ESC to quit)",
        (10, 28),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.7,
        (255, 255, 0),
        2,
        cv2.LINE_AA,
    )
    return frame


def main() -> None:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="Plant disease detection (NCNN + Laptop Camera)")
    parser.add_argument("--model-dir", type=Path, default=base_dir / "PlantDiseaseDetection_ncnn_model")
    parser.add_argument("--classes", type=Path, default=base_dir / "class_names.json")
    parser.add_argument("--camera", type=int, default=0, help="Camera index (default: 0)")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--conf", type=float, default=0.25, help="Confidence threshold")
    parser.add_argument("--iou", type=float, default=0.45, help="NMS IoU threshold")
    parser.add_argument("--threads", type=int, default=os.cpu_count() or 4, help="NCNN CPU threads")
    parser.add_argument("--mirror", action="store_true", help="Flip webcam horizontally")
    args = parser.parse_args()

    input_size, class_names = load_ncnn_metadata(args.model_dir, args.classes)

    net = ncnn.Net()
    net.opt.num_threads = args.threads
    net.opt.use_vulkan_compute = False
    net.opt.use_fp16_packed = False
    net.opt.use_fp16_storage = False
    net.opt.use_fp16_arithmetic = False
    net.load_param(str(args.model_dir / "model.ncnn.param"))
    net.load_model(str(args.model_dir / "model.ncnn.bin"))

    cam = CameraStream(args.camera, args.width, args.height)
    print(
        f"Running NCNN ({args.model_dir.name}, imgsz={input_size}, classes={len(class_names)}) "
        f"on camera {args.camera} (threads={args.threads}). Press 'q' or ESC to quit."
    )

    try:
        while True:
            t0 = time.perf_counter()
            ok, frame = cam.read()
            if not ok or frame is None:
                print("Failed to grab frame from laptop camera.")
                time.sleep(0.05)
                continue

            if args.mirror:
                frame = cv2.flip(frame, 1)

            padded, scale, pad = letterbox(frame, input_size)
            mat_in = ncnn.Mat.from_pixels(
                padded.tobytes(),
                ncnn.Mat.PixelType.PIXEL_BGR2RGB,
                input_size,
                input_size,
            )
            mat_in.substract_mean_normalize([0.0, 0.0, 0.0], [1.0 / 255.0, 1.0 / 255.0, 1.0 / 255.0])

            with net.create_extractor() as ex:
                ex.input("in0", mat_in)
                _, mat_out = ex.extract("out0")
                output = np.array(mat_out)

            detections = postprocess(
                output,
                scale,
                pad,
                frame.shape[:2],
                args.conf,
                args.iou,
            )

            fps = 1.0 / max(time.perf_counter() - t0, 1e-6)

            if detections:
                summary = ", ".join(
                    f"{class_names[cid]} ({score:.2f})" for cid, score, _ in detections
                )
                print(f"[{fps:.1f} FPS] {summary}")

            annotated = draw_detections(frame, detections, class_names, fps)
            cv2.imshow("Plant Disease Detection (PC Webcam)", annotated)
            if cv2.waitKey(1) & 0xFF in (ord("q"), 27):
                break
    except KeyboardInterrupt:
        pass
    finally:
        cam.release()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
