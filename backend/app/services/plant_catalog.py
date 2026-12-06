"""Plant catalog & dynamic agronomic profile generator backed by JK-TK/PlantDiseaseDetection."""

from __future__ import annotations

import hashlib
import json
import re
import time
from typing import Any

import httpx

from app.core.config import Settings, get_settings

HF_MODEL_REPO = "JK-TK/PlantDiseaseDetection"
HF_MODEL_URL = f"https://huggingface.co/{HF_MODEL_REPO}"

# Exact 116 detection class labels from JK-TK/PlantDiseaseDetection.
HF_PLANT_DISEASE_CLASSES: tuple[str, ...] = (
    "corn rust",
    "cherry leaf",
    "soybean leaf",
    "strawberry leaf",
    "corn northern leaf blight",
    "coffee leaf",
    "cauliflower alternaria leaf spot",
    "celery leaf",
    "strawberry anthracnose",
    "basil leaf",
    "citrus greening disease",
    "grape downy mildew",
    "blueberry rust",
    "celery anthracnose",
    "ginger leaf",
    "cucumber angular leaf spot",
    "broccoli downy mildew",
    "blueberry leaf",
    "cucumber bacterial wilt",
    "grape leaf",
    "garlic leaf",
    "plum leaf",
    "ginger sheath blight",
    "rice leaf",
    "cabbage leaf",
    "corn gray leaf spot",
    "eggplant leaf",
    "basil downy mildew",
    "tomato bacterial leaf spot",
    "cherry leaf spot",
    "cucumber leaf",
    "apple black rot",
    "eggplant cercospora leaf spot",
    "maple leaf",
    "cucumber powdery mildew",
    "bean rust",
    "rice sheath blight",
    "zucchini yellow mosaic virus",
    "bean leaf",
    "citrus canker",
    "peach leaf curl",
    "maple tar spot",
    "tomato leaf mold",
    "plum pocket disease",
    "tomato early blight",
    "cherry powdery mildew",
    "grape leaf spot",
    "bell pepper leaf spot",
    "apple rust",
    "cabbage alternaria leaf spot",
    "tobacco mosaic virus",
    "apple mosaic virus",
    "potato late blight",
    "tomato septoria leaf spot",
    "potato leaf",
    "lettuce mosaic virus",
    "garlic leaf blight",
    "grapevine leafroll disease",
    "carrot cavity spot",
    "cauliflower leaf",
    "rice blast",
    "tomato late blight",
    "banana panama disease",
    "ginger leaf spot",
    "garlic rust",
    "banana leaf",
    "lettuce downy mildew",
    "grape black rot",
    "raspberry leaf",
    "tomato mosaic virus",
    "tomato leaf",
    "squash powdery mildew",
    "squash leaf",
    "corn leaf",
    "lettuce leaf",
    "tobacco leaf",
    "bean halo blight",
    "apple leaf",
    "bell pepper leaf",
    "broccoli leaf",
    "apple scab",
    "strawberry leaf scorch",
    "corn smut",
    "coffee leaf rust",
    "peach leaf",
    "bean mosaic virus",
    "celery early blight",
    "potato early blight",
    "tomato yellow leaf curl virus",
    "Cassava Bacterial Blight",
    "Cassava Brown Leaf Spot",
    "Cassava Healthy",
    "Cassava Mosaic",
    "Cassava Root Rot",
    "Corn Brown Spots",
    "Corn Charcoal",
    "Corn Chlorotic Leaf Spot",
    "Corn Gray leaf spot",
    "Corn Healthy",
    "Corn Insects Damages",
    "Corn Mildew",
    "Corn Purple Discoloration",
    "Corn Smut",
    "Corn Streak",
    "Corn Stripe",
    "Corn Violet Decoloration",
    "Corn Yellow Spots",
    "Corn Yellowing",
    "Corn leaf blight",
    "Corn rust leaf",
    "Tomato Brown Spots",
    "Tomato bacterial wilt",
    "Tomato blight leaf",
    "Tomato healthy",
    "Tomato leaf mosaic virus",
    "Tomato leaf yellow virus",
)

# Multi-word plant prefixes in JK-TK/PlantDiseaseDetection classes.
_MULTIWORD_PLANT_PREFIXES: tuple[tuple[str, str], ...] = (
    ("bell pepper", "Bell Pepper"),
    ("grapevine", "Grape"),
)

# Common bilingual / legacy aliases mapped to canonical plant names.
_PLANT_ALIASES: dict[str, str] = {
    "tomate": "Tomato",
    "tomatoes": "Tomato",
    "tomato": "Tomato",
    "basilic": "Basil",
    "basil": "Basil",
    "laitue": "Lettuce",
    "lettuce": "Lettuce",
    "fraise": "Strawberry",
    "fraises": "Strawberry",
    "strawberry": "Strawberry",
    "strawberries": "Strawberry",
    "poivron": "Bell Pepper",
    "poivrons": "Bell Pepper",
    "pepper": "Bell Pepper",
    "peppers": "Bell Pepper",
    "bell pepper": "Bell Pepper",
    "mais": "Corn",
    "maïs": "Corn",
    "corn": "Corn",
    "manioc": "Cassava",
    "cassava": "Cassava",
    "pomme": "Apple",
    "apple": "Apple",
    "banane": "Banana",
    "banana": "Banana",
    "haricot": "Bean",
    "bean": "Bean",
    "myrtille": "Blueberry",
    "blueberry": "Blueberry",
    "brocoli": "Broccoli",
    "broccoli": "Broccoli",
    "chou": "Cabbage",
    "cabbage": "Cabbage",
    "carotte": "Carrot",
    "carrot": "Carrot",
    "chou-fleur": "Cauliflower",
    "cauliflower": "Cauliflower",
    "celeri": "Celery",
    "céleri": "Celery",
    "celery": "Celery",
    "cerise": "Cherry",
    "cherry": "Cherry",
    "agrume": "Citrus",
    "citron": "Citrus",
    "citrus": "Citrus",
    "cafe": "Coffee",
    "café": "Coffee",
    "coffee": "Coffee",
    "concombre": "Cucumber",
    "cucumber": "Cucumber",
    "aubergine": "Eggplant",
    "eggplant": "Eggplant",
    "ail": "Garlic",
    "garlic": "Garlic",
    "gingembre": "Ginger",
    "ginger": "Ginger",
    "raisin": "Grape",
    "vigne": "Grape",
    "grape": "Grape",
    "grapevine": "Grape",
    "erable": "Maple",
    "érable": "Maple",
    "maple": "Maple",
    "peche": "Peach",
    "pêche": "Peach",
    "peach": "Peach",
    "prune": "Plum",
    "plum": "Plum",
    "pomme de terre": "Potato",
    "potato": "Potato",
    "framboise": "Raspberry",
    "raspberry": "Raspberry",
    "riz": "Rice",
    "rice": "Rice",
    "soja": "Soybean",
    "soybean": "Soybean",
    "courge": "Squash",
    "squash": "Squash",
    "tabac": "Tobacco",
    "tobacco": "Tobacco",
    "courgette": "Zucchini",
    "zucchini": "Zucchini",
}

# Botanical crop guilds used to parameterize FAO-56 stage generation.
_CROP_GUILD_MEMBERS: dict[str, set[str]] = {
    "fruiting_vine": {"tomato", "cucumber", "squash", "zucchini", "eggplant", "bell_pepper"},
    "leafy_green": {"lettuce", "cabbage", "cauliflower", "broccoli", "celery"},
    "herb_aromatic": {"basil", "garlic", "ginger"},
    "berry_bush": {"strawberry", "blueberry", "raspberry"},
    "cereal_legume": {"corn", "rice", "soybean", "bean"},
    "root_tuber": {"potato", "carrot", "cassava"},
    "woody_orchard": {"apple", "cherry", "peach", "plum", "grape", "citrus", "coffee", "maple"},
    "tropical_broadleaf": {"banana", "tobacco"},
}

# Guild physiological baselines (min, max) used to generate distinct stage profiles.
_GUILD_PARAMS: dict[str, dict[str, Any]] = {
    "fruiting_vine": {
        "child_kc": (0.60, 0.72),
        "adult_kc": (1.02, 1.18),
        "child_water_ml": (200.0, 270.0),
        "adult_water_ml": (350.0, 460.0),
        "moisture_band": (52.0, 74.0),
        "temp_band": (18.0, 29.0),
        "humidity_band": (50.0, 75.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "leafy_green": {
        "child_kc": (0.65, 0.76),
        "adult_kc": (0.92, 1.05),
        "child_water_ml": (150.0, 215.0),
        "adult_water_ml": (240.0, 340.0),
        "moisture_band": (56.0, 78.0),
        "temp_band": (14.0, 24.0),
        "humidity_band": (55.0, 80.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "herb_aromatic": {
        "child_kc": (0.55, 0.66),
        "adult_kc": (0.82, 0.96),
        "child_water_ml": (125.0, 180.0),
        "adult_water_ml": (205.0, 290.0),
        "moisture_band": (45.0, 67.0),
        "temp_band": (17.0, 28.0),
        "humidity_band": (45.0, 70.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "berry_bush": {
        "child_kc": (0.54, 0.65),
        "adult_kc": (0.88, 1.04),
        "child_water_ml": (165.0, 225.0),
        "adult_water_ml": (275.0, 370.0),
        "moisture_band": (50.0, 72.0),
        "temp_band": (15.0, 26.0),
        "humidity_band": (52.0, 75.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "cereal_legume": {
        "child_kc": (0.52, 0.68),
        "adult_kc": (1.00, 1.20),
        "child_water_ml": (180.0, 255.0),
        "adult_water_ml": (330.0, 485.0),
        "moisture_band": (50.0, 74.0),
        "temp_band": (18.0, 32.0),
        "humidity_band": (48.0, 76.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "root_tuber": {
        "child_kc": (0.48, 0.60),
        "adult_kc": (0.92, 1.10),
        "child_water_ml": (155.0, 220.0),
        "adult_water_ml": (290.0, 410.0),
        "moisture_band": (47.0, 68.0),
        "temp_band": (16.0, 28.0),
        "humidity_band": (48.0, 72.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "woody_orchard": {
        "child_kc": (0.52, 0.66),
        "adult_kc": (0.86, 1.05),
        "child_water_ml": (210.0, 285.0),
        "adult_water_ml": (400.0, 550.0),
        "moisture_band": (44.0, 66.0),
        "temp_band": (15.0, 29.0),
        "humidity_band": (45.0, 72.0),
        "child_photoperiod": 15,
        "adult_photoperiod": 13,
    },
    "tropical_broadleaf": {
        "child_kc": (0.66, 0.76),
        "adult_kc": (1.05, 1.20),
        "child_water_ml": (250.0, 330.0),
        "adult_water_ml": (460.0, 610.0),
        "moisture_band": (55.0, 76.0),
        "temp_band": (20.0, 32.0),
        "humidity_band": (58.0, 82.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
    "general_crop": {
        "child_kc": (0.55, 0.68),
        "adult_kc": (0.90, 1.08),
        "child_water_ml": (175.0, 240.0),
        "adult_water_ml": (300.0, 420.0),
        "moisture_band": (48.0, 70.0),
        "temp_band": (17.0, 28.0),
        "humidity_band": (50.0, 74.0),
        "child_photoperiod": 16,
        "adult_photoperiod": 14,
    },
}


def normalize_plant_id(raw: str) -> str:
    """Normalize any raw species string or alias into a canonical snake_case plant id."""
    cleaned = re.sub(r"\([^)]*\)", "", str(raw or "")).strip().lower()
    cleaned = re.sub(r"[_-]+", " ", cleaned)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if not cleaned or cleaned in {"mixed", "unknown", "other"}:
        return "tomato"
    if cleaned in _PLANT_ALIASES:
        return re.sub(r"\s+", "_", _PLANT_ALIASES[cleaned].lower())
    for alias, canonical in _PLANT_ALIASES.items():
        if alias in cleaned:
            return re.sub(r"\s+", "_", canonical.lower())
    slug = re.sub(r"[^a-z0-9]+", "_", cleaned).strip("_")
    return slug or "tomato"


def resolve_plant_name(raw: str) -> str:
    """Return a clean human-readable display name for a plant species string."""
    cleaned = re.sub(r"\([^)]*\)", "", str(raw or "")).strip()
    lower = re.sub(r"[_-]+", " ", cleaned).lower().strip()
    if not lower or lower in {"mixed", "unknown", "other"}:
        return "Tomato"
    if lower in _PLANT_ALIASES:
        return _PLANT_ALIASES[lower]
    for alias, canonical in _PLANT_ALIASES.items():
        if alias in lower:
            return canonical
    return " ".join(part.capitalize() for part in lower.split())


def extract_plant_from_hf_class(class_label: str) -> str:
    """Extract canonical plant name from a JK-TK/PlantDiseaseDetection class label."""
    norm = re.sub(r"[_]+", " ", str(class_label or "")).strip()
    lower = norm.lower()
    for prefix, canonical in _MULTIWORD_PLANT_PREFIXES:
        if lower.startswith(prefix):
            return canonical
    first_word = lower.split()[0] if lower else "tomato"
    return _PLANT_ALIASES.get(first_word, first_word.capitalize())


def extract_plants_from_hf_classes(
    classes: tuple[str, ...] | list[str] = HF_PLANT_DISEASE_CLASSES,
) -> dict[str, dict[str, Any]]:
    """Group all JK-TK/PlantDiseaseDetection classes by canonical plant type."""
    grouped: dict[str, dict[str, Any]] = {}
    for label in classes:
        name = extract_plant_from_hf_class(label)
        pid = normalize_plant_id(name)
        entry = grouped.setdefault(
            pid,
            {"id": pid, "name": name, "disease_classes": []},
        )
        if label not in entry["disease_classes"]:
            entry["disease_classes"].append(label)
    return dict(sorted(grouped.items(), key=lambda kv: kv[1]["name"]))


def fetch_hf_model_classes(timeout_sec: float = 4.0) -> list[str] | None:
    """Optionally inspect Hugging Face metadata for JK-TK/PlantDiseaseDetection classes."""
    try:
        with httpx.Client(timeout=timeout_sec) as client:
            resp = client.get(f"https://huggingface.co/api/models/{HF_MODEL_REPO}")
            if resp.status_code != 200:
                return None
            data = resp.json()
            tags = data.get("cardData", {}).get("tags") or data.get("tags") or []
            if isinstance(tags, list) and tags:
                return None
    except Exception:
        return None
    return None


def _guild_for_plant(plant_id: str) -> str:
    for guild, members in _CROP_GUILD_MEMBERS.items():
        if plant_id in members:
            return guild
    return "general_crop"


def _seeded_unit(seed_key: str, salt: str) -> float:
    digest = hashlib.sha256(f"{seed_key}:{salt}".encode("utf-8")).digest()
    val = int.from_bytes(digest[:4], "big")
    return val / 0xFFFFFFFF


def _lerp(bounds: tuple[float, float], t: float, decimals: int = 1) -> float:
    lo, hi = bounds
    return round(lo + (hi - lo) * t, decimals)


def _generate_stage_profile(
    plant_id: str,
    guild_cfg: dict[str, Any],
    stage: str,
) -> dict[str, Any]:
    is_child = stage == "child"
    u_water = _seeded_unit(plant_id, f"{stage}_water")
    u_kc = _seeded_unit(plant_id, f"{stage}_kc")
    u_moist = _seeded_unit(plant_id, f"{stage}_moisture")
    u_temp = _seeded_unit(plant_id, f"{stage}_temp")
    u_hum = _seeded_unit(plant_id, f"{stage}_hum")

    m_lo, m_hi = guild_cfg["moisture_band"]
    if plant_id == "rice":
        m_lo, m_hi = 64.0, 84.0
    m_shift = (u_moist - 0.5) * 4.0 + (-2.0 if is_child else 1.5)
    opt_m_min = round(max(35.0, min(72.0, m_lo + m_shift)), 1)
    opt_m_max = round(max(opt_m_min + 10.0, min(88.0, m_hi + m_shift)), 1)
    target_m = round((opt_m_min + opt_m_max) / 2.0, 1)

    t_lo, t_hi = guild_cfg["temp_band"]
    t_shift = (u_temp - 0.5) * 2.0
    opt_t_min = round(t_lo + t_shift + (1.0 if is_child else 0.0), 1)
    opt_t_max = round(max(opt_t_min + 6.0, t_hi + t_shift - (1.0 if is_child else 0.0)), 1)

    h_lo, h_hi = guild_cfg["humidity_band"]
    h_shift = (u_hum - 0.5) * 4.0 + (3.0 if is_child else 0.0)
    opt_h_min = round(max(35.0, min(75.0, h_lo + h_shift)), 1)
    opt_h_max = round(max(opt_h_min + 12.0, min(90.0, h_hi + h_shift)), 1)

    kc = _lerp(guild_cfg["child_kc" if is_child else "adult_kc"], u_kc, decimals=2)
    water_ml = _lerp(
        guild_cfg["child_water_ml" if is_child else "adult_water_ml"],
        u_water,
        decimals=0,
    )
    photoperiod = int(
        guild_cfg["child_photoperiod" if is_child else "adult_photoperiod"]
    )

    return {
        "water_ml_per_plant": float(water_ml),
        "kc": float(kc),
        "photoperiod_hours": photoperiod,
        "optimal_moisture_min": opt_m_min,
        "optimal_moisture_max": opt_m_max,
        "target_moisture_pct": target_m,
        "optimal_temp_min_c": opt_t_min,
        "optimal_temp_max_c": opt_t_max,
        "optimal_humidity_min": opt_h_min,
        "optimal_humidity_max": opt_h_max,
    }


def _try_llm_generate_profile(
    plant_name: str,
    settings: Settings,
) -> dict[str, Any] | None:
    """Attempt structured agronomic profile generation via configured Gemini or Local LLM."""
    prompt = (
        f"Generate greenhouse agronomic parameters for plant '{plant_name}' as JSON only with keys "
        "'child' and 'adult'. Each stage must contain numeric keys: "
        "water_ml_per_plant (daily mL per plant, 80..900), kc (FAO-56 crop coefficient 0.4..1.35), "
        "photoperiod_hours (int 10..18), optimal_moisture_min (35..75), optimal_moisture_max (50..88), "
        "target_moisture_pct (42..82), optimal_temp_min_c (10..24), optimal_temp_max_c (20..36), "
        "optimal_humidity_min (35..75), optimal_humidity_max (55..92). Return raw JSON object only."
    )
    raw_text: str | None = None
    if settings.GEMINI_API_KEY and settings.LLM_PROVIDER in ("auto", "gemini"):
        try:
            from google import genai  # type: ignore

            client = genai.Client(api_key=settings.GEMINI_API_KEY)
            resp = client.models.generate_content(
                model=settings.GEMINI_MODEL,
                contents=prompt,
            )
            raw_text = (resp.text or "").strip()
        except Exception:
            raw_text = None

    if raw_text is None and settings.LOCAL_LLM_BASE_URL:
        try:
            base = settings.LOCAL_LLM_BASE_URL.rstrip("/")
            with httpx.Client(timeout=min(12.0, settings.LOCAL_LLM_TIMEOUT_SECONDS)) as client:
                resp = client.post(
                    f"{base}/chat/completions",
                    headers={"Authorization": f"Bearer {settings.LOCAL_LLM_API_KEY}"},
                    json={
                        "model": settings.LOCAL_LLM_MODEL,
                        "messages": [{"role": "user", "content": prompt}],
                        "temperature": 0.2,
                        "max_tokens": 500,
                    },
                )
                if resp.status_code == 200:
                    choices = resp.json().get("choices") or []
                    if choices:
                        raw_text = str(choices[0].get("message", {}).get("content", "")).strip()
        except Exception:
            raw_text = None

    if not raw_text:
        return None

    match = re.search(r"\{.*\}", raw_text, flags=re.DOTALL)
    if not match:
        return None
    try:
        parsed = json.loads(match.group(0))
        if not isinstance(parsed, dict):
            return None
        for st in ("child", "adult"):
            s = parsed.get(st)
            if not isinstance(s, dict):
                return None
            required = (
                "water_ml_per_plant",
                "kc",
                "photoperiod_hours",
                "optimal_moisture_min",
                "optimal_moisture_max",
                "target_moisture_pct",
                "optimal_temp_min_c",
                "optimal_temp_max_c",
                "optimal_humidity_min",
                "optimal_humidity_max",
            )
            if not all(k in s for k in required):
                return None
        return {
            "child": {k: float(parsed["child"][k]) for k in parsed["child"] if k != "photoperiod_hours"}
            | {"photoperiod_hours": int(round(float(parsed["child"]["photoperiod_hours"])))},
            "adult": {k: float(parsed["adult"][k]) for k in parsed["adult"] if k != "photoperiod_hours"}
            | {"photoperiod_hours": int(round(float(parsed["adult"]["photoperiod_hours"])))},
        }
    except Exception:
        return None


def generate_plant_profile(
    plant_name: str,
    *,
    disease_classes: list[str] | None = None,
    use_llm: bool = False,
    settings: Settings | None = None,
) -> dict[str, Any]:
    """Generate child & adult agronomic parameters for a plant type."""
    canonical_name = resolve_plant_name(plant_name)
    plant_id = normalize_plant_id(canonical_name)
    guild = _guild_for_plant(plant_id)
    guild_cfg = _GUILD_PARAMS[guild]

    if disease_classes is None:
        catalog = extract_plants_from_hf_classes()
        disease_classes = list(catalog.get(plant_id, {}).get("disease_classes", []))

    stages: dict[str, Any] | None = None
    generated_by = "fao56_guild_generator"
    if use_llm:
        cfg = settings or get_settings()
        stages = _try_llm_generate_profile(canonical_name, cfg)
        if stages is not None:
            generated_by = "llm_fao56_generator"

    if stages is None:
        stages = {
            "child": _generate_stage_profile(plant_id, guild_cfg, "child"),
            "adult": _generate_stage_profile(plant_id, guild_cfg, "adult"),
        }

    return {
        "id": plant_id,
        "name": canonical_name,
        "source_model": HF_MODEL_REPO,
        "source_url": HF_MODEL_URL,
        "guild": guild,
        "disease_classes": disease_classes,
        "child": stages["child"],
        "adult": stages["adult"],
        "generated_by": generated_by,
        "updated_at": int(time.time()),
    }


def generate_all_plant_profiles(
    *,
    use_llm: bool = False,
    settings: Settings | None = None,
) -> list[dict[str, Any]]:
    """Generate DB profiles for every plant type extracted from JK-TK/PlantDiseaseDetection."""
    grouped = extract_plants_from_hf_classes()
    return [
        generate_plant_profile(
            entry["name"],
            disease_classes=entry["disease_classes"],
            use_llm=use_llm,
            settings=settings,
        )
        for entry in grouped.values()
    ]
