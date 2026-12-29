"""Score stations with the pre-trained models in ./models (exported from BigQuery ML).

Each model folder holds model.json (XGBoost), assets/model_metadata.json and the
vocabulary file for the province column. This reproduces BigQuery ML's own
preprocessing: numeric NULL -> training mean, province -> index in the saved vocabulary.
"""
import json
import math
from pathlib import Path

import numpy as np
import xgboost as xgb

MODELS_DIR = Path(__file__).parent / "models"
HORIZONS = {"1day": "model_fire_1day", "3day": "model_fire_3day", "7day": "model_fire_7day"}


class FireModel:
    def __init__(self, model_dir):
        model_dir = Path(model_dir)
        self.booster = xgb.Booster()
        self.booster.load_model(str(model_dir / "model.json"))
        meta = json.loads((model_dir / "assets" / "model_metadata.json").read_text())
        self.features = meta["feature_names"]
        self.stats = meta["features"]
        self.positive_index = meta["class_names"].index("1")
        self.vocab = {}
        for i, name in enumerate(self.features):
            enc = self.stats[name].get("encode_type")
            if enc in ("ohe", "categorical_label"):
                lines = (model_dir / "assets" / f"{i}_categorical_label.txt").read_text().splitlines()
                self.vocab[name] = lines
            elif enc not in (None, "numerical_identity"):
                raise ValueError(f"Unsupported encoding {enc} for {name}")

    def _encode(self, row):
        out = []
        for name in self.features:
            value = row.get(name)
            if name in self.vocab:
                text = "_null_filler" if value is None else str(value)
                vocab = self.vocab[name]
                if text not in vocab and text.strip() in vocab:
                    text = text.strip()
                out.append(float(vocab.index(text)) if text in vocab else np.nan)
            else:
                if value is None or (isinstance(value, float) and math.isnan(value)):
                    value = self.stats[name]["mean"]
                out.append(float(value))
        return out

    def predict_proba(self, rows):
        """Probability of a large fire for each dict in rows."""
        if not rows:
            return []
        matrix = np.array([self._encode(r) for r in rows], dtype=float)
        probs = self.booster.predict(xgb.DMatrix(matrix, feature_names=None))
        probs = np.asarray(probs)
        if probs.ndim == 1:  # binary:logistic returns P(class 1 in training encoding)
            return probs.tolist()
        return probs[:, self.positive_index].tolist()


def load_models():
    return {h: FireModel(MODELS_DIR / d) for h, d in HORIZONS.items()}


def score(rows, models=None):
    """Return {wmo: {'1day': p, '3day': p, '7day': p}} for feature rows (dicts with wmo)."""
    models = models or load_models()
    result = {r["wmo"]: {} for r in rows}
    for horizon, model in models.items():
        for r, p in zip(rows, model.predict_proba(rows)):
            result[r["wmo"]][horizon] = float(p)
    return result
