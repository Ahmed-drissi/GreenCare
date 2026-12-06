#!/usr/bin/env python3
"""Download JK-TK/PlantDiseaseDetection from Hugging Face and export it to NCNN."""

import argparse
from pathlib import Path

from ultralytics import YOLO


def main() -> None:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="Export JK-TK/PlantDiseaseDetection to NCNN")
    parser.add_argument("--repo", default="JK-TK/PlantDiseaseDetection", help="Hugging Face repo ID")
    parser.add_argument("--filename", default="PlantDiseaseDetection.pt", help="Weights filename")
    parser.add_argument("--imgsz", type=int, default=320, help="Export image size (320 recommended for Pi 4, 640 for max accuracy)")
    parser.add_argument("--half", action="store_true", help="Export FP16 NCNN weights (smaller, faster)")
    args = parser.parse_args()

    local_weights = base_dir / args.filename
    if local_weights.exists():
        weights_path = str(local_weights)
        print(f"Using existing local weights: {weights_path}")
    else:
        from huggingface_hub import hf_hub_download

        print(f"Downloading {args.filename} from {args.repo}...")
        weights_path = hf_hub_download(
            repo_id=args.repo,
            filename=args.filename,
            local_dir=str(base_dir),
        )
        print(f"Downloaded to: {weights_path}")

    print(f"Exporting to NCNN (imgsz={args.imgsz}, half={args.half})...")
    model = YOLO(weights_path)
    ncnn_dir = model.export(format="ncnn", imgsz=args.imgsz, half=args.half)
    print(f"NCNN model exported to: {ncnn_dir}")


if __name__ == "__main__":
    main()
