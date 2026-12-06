#!/usr/bin/env python3
"""Download Daksh159/plant-disease-mobilenetv2 and export it to NCNN for Raspberry Pi."""

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

import torch
import torch.nn as nn
from huggingface_hub import hf_hub_download
from torchvision import models


PLANTVILLAGE_38_CLASSES = [
    "Apple___Apple_scab",
    "Apple___Black_rot",
    "Apple___Cedar_apple_rust",
    "Apple___healthy",
    "Blueberry___healthy",
    "Cherry_(including_sour)___Powdery_mildew",
    "Cherry_(including_sour)___healthy",
    "Corn_(maize)___Cercospora_leaf_spot Gray_leaf_spot",
    "Corn_(maize)___Common_rust_",
    "Corn_(maize)___Northern_Leaf_Blight",
    "Corn_(maize)___healthy",
    "Grape___Black_rot",
    "Grape___Esca_(Black_Measles)",
    "Grape___Leaf_blight_(Isariopsis_Leaf_Spot)",
    "Grape___healthy",
    "Orange___Haunglongbing_(Citrus_greening)",
    "Peach___Bacterial_spot",
    "Peach___healthy",
    "Pepper,_bell___Bacterial_spot",
    "Pepper,_bell___healthy",
    "Potato___Early_blight",
    "Potato___Late_blight",
    "Potato___healthy",
    "Raspberry___healthy",
    "Soybean___healthy",
    "Squash___Powdery_mildew",
    "Strawberry___Leaf_scorch",
    "Strawberry___healthy",
    "Tomato___Bacterial_spot",
    "Tomato___Early_blight",
    "Tomato___Late_blight",
    "Tomato___Leaf_Mold",
    "Tomato___Septoria_leaf_spot",
    "Tomato___Spider_mites Two-spotted_spider_mite",
    "Tomato___Target_Spot",
    "Tomato___Tomato_Yellow_Leaf_Curl_Virus",
    "Tomato___Tomato_mosaic_virus",
    "Tomato___healthy",
]


def build_mobilenetv2(num_classes: int) -> nn.Module:
    """Build MobileNetV2 with the Daksh159 classification head."""
    model = models.mobilenet_v2(weights=None)
    in_features = model.classifier[1].in_features
    model.classifier[1] = nn.Sequential(
        nn.Dropout(0.2),
        nn.Linear(in_features, num_classes),
    )
    return model


def main() -> None:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="Export Daksh159/plant-disease-mobilenetv2 to NCNN")
    parser.add_argument("--repo", default="Daksh159/plant-disease-mobilenetv2")
    parser.add_argument("--out-dir", type=Path, default=base_dir / "mobilenetv2_ncnn_model")
    parser.add_argument("--imgsz", type=int, default=224)
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    weights_path = args.out_dir / "mobilenetv2_plant.pth"
    classes_path = args.out_dir / "class_names.json"

    if not weights_path.exists():
        print(f"Downloading mobilenetv2_plant.pth from {args.repo}...")
        hf_hub_download(repo_id=args.repo, filename="mobilenetv2_plant.pth", local_dir=str(args.out_dir))

    if not classes_path.exists():
        try:
            hf_hub_download(repo_id=args.repo, filename="class_names.json", local_dir=str(args.out_dir))
        except Exception:
            classes_path.write_text(json.dumps(PLANTVILLAGE_38_CLASSES, indent=2), encoding="utf-8")

    class_data = json.loads(classes_path.read_text(encoding="utf-8"))
    num_classes = len(class_data)
    print(f"Loaded {num_classes} classes.")

    state = torch.load(weights_path, map_location="cpu", weights_only=True)
    if isinstance(state, dict) and "state_dict" in state:
        state = state["state_dict"]

    model = build_mobilenetv2(num_classes)
    model.load_state_dict(state)
    model.eval()

    ts_path = args.out_dir / "mobilenetv2_plant.pt"
    example = torch.randn(1, 3, args.imgsz, args.imgsz)
    traced = torch.jit.trace(model, example)
    traced.save(str(ts_path))

    print("Converting TorchScript -> NCNN with pnnx...")
    pnnx_bin = shutil.which("pnnx") or str(Path(sys.executable).parent / "pnnx")
    if Path(pnnx_bin).exists():
        cmd = [pnnx_bin, str(ts_path), f"inputshape=[1,3,{args.imgsz},{args.imgsz}]"]
    else:
        cmd = [sys.executable, "-m", "pnnx", str(ts_path), f"inputshape=[1,3,{args.imgsz},{args.imgsz}]"]

    subprocess.run(cmd, cwd=str(args.out_dir), check=True)

    for ext in ("param", "bin"):
        src = args.out_dir / f"mobilenetv2_plant.ncnn.{ext}"
        dst = args.out_dir / f"model.ncnn.{ext}"
        if src.exists():
            src.replace(dst)

    print(f"NCNN model ready in: {args.out_dir}")


if __name__ == "__main__":
    main()
