#!/usr/bin/env python3
"""Export a YOLO .pt model (e.g., best.pt or PlantDiseaseDetection.pt) to ONNX."""

import argparse
from pathlib import Path

from ultralytics import YOLO


def main() -> None:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="Export YOLO .pt model to ONNX")
    parser.add_argument("--weights", type=Path, default=base_dir / "best.pt", help="Path to .pt weights")
    parser.add_argument("--imgsz", type=int, default=320, help="Export image size (320 recommended for Pi 4)")
    parser.add_argument("--opset", type=int, default=12, help="ONNX opset version")
    args = parser.parse_args()

    print(f"Exporting {args.weights} to ONNX (imgsz={args.imgsz}, opset={args.opset})...")
    model = YOLO(str(args.weights))
    onnx_path = model.export(format="onnx", imgsz=args.imgsz, simplify=True, opset=args.opset)
    print(f"ONNX model exported to: {onnx_path}")


if __name__ == "__main__":
    main()
