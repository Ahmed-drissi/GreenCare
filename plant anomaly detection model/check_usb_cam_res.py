#!/usr/bin/env python3
"""Inspect a USB camera's actual resolution, FPS, pixel format, and supported V4L2 modes."""

import argparse
import shutil
import subprocess

import cv2


def decode_fourcc(fourcc_int: int) -> str:
    """Convert OpenCV integer FOURCC code to a 4-character string."""
    if fourcc_int <= 0:
        return "UNKNOWN"
    chars = [chr((fourcc_int >> (8 * i)) & 0xFF) for i in range(4)]
    return "".join(c if 32 <= ord(c) < 127 else "?" for c in chars)


def list_v4l2_formats(index: int) -> None:
    """Print supported formats and resolutions using v4l2-ctl if available."""
    if not shutil.which("v4l2-ctl"):
        print("\n(Tip: install v4l-utils with `sudo apt install v4l-utils` to list all supported modes.)")
        return

    device = f"/dev/video{index}"
    print(f"\nSupported V4L2 formats & resolutions for {device}:")
    res = subprocess.run(
        ["v4l2-ctl", "-d", device, "--list-formats-ext"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode == 0 and res.stdout.strip():
        print(res.stdout.strip())
    else:
        print(res.stderr.strip() or f"Could not query {device} with v4l2-ctl.")


def main() -> None:
    parser = argparse.ArgumentParser(description="Check USB camera resolution on Raspberry Pi")
    parser.add_argument("--camera", type=int, default=0, help="USB camera index (/dev/videoN)")
    parser.add_argument("--width", type=int, default=0, help="Optional width to request (0 = camera default)")
    parser.add_argument("--height", type=int, default=0, help="Optional height to request (0 = camera default)")
    args = parser.parse_args()

    cap = cv2.VideoCapture(args.camera, cv2.CAP_V4L2)
    if not cap.isOpened():
        cap = cv2.VideoCapture(args.camera)
    if not cap.isOpened():
        raise RuntimeError(f"Could not open USB camera /dev/video{args.camera}")

    if args.width > 0:
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, args.width)
    if args.height > 0:
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, args.height)

    prop_w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    prop_h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    fps = cap.get(cv2.CAP_PROP_FPS)
    fourcc = decode_fourcc(int(cap.get(cv2.CAP_PROP_FOURCC)))

    ok, frame = cap.read()
    cap.release()

    print(f"Camera: /dev/video{args.camera}")
    print(f"Reported property resolution: {prop_w}x{prop_h} @ {fps:.1f} FPS (FOURCC: {fourcc})")
    if ok and frame is not None:
        h, w = frame.shape[:2]
        channels = frame.shape[2] if frame.ndim == 3 else 1
        print(f"Actual captured frame size:   {w}x{h} ({channels} channels)")
    else:
        print("Warning: Camera opened, but failed to capture a test frame.")

    list_v4l2_formats(args.camera)


if __name__ == "__main__":
    main()
