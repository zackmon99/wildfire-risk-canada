#!/bin/bash
# =============================================================================
# Export the three trained BigQuery ML models (XGBoost Booster format) into
# functions/download/models/ so they ship with the repo and the function can
# score without BigQuery ML. Run it after retraining (sql/04_*.sql).
# Needs bigquery.models.export and write access to the bucket.
# Usage:  ./scripts/export_models.sh
# =============================================================================

set -e

PROJECT_ID="${PROJECT_ID:-wildfire-507219}"
BUCKET="${BUCKET:-wildfire-fire-weather-raw}"
FEATURES_DATASET="${FEATURES_DATASET:-wildfire_features}"
LOCATION="${LOCATION:-northamerica-northeast1}"
OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/functions/download/models"
mkdir -p "$OUT_DIR"

for horizon in 1day 3day 7day; do
    model="model_fire_${horizon}"
    dest="gs://${BUCKET}/model_export/${model}"
    echo "Exporting ${model} -> ${dest}"
    bq --location="$LOCATION" extract \
        --destination_format ML_XGBOOST_BOOSTER \
        --model "${PROJECT_ID}:${FEATURES_DATASET}.${model}" \
        "$dest"

    rm -rf "${OUT_DIR:?}/${model}"
    mkdir -p "${OUT_DIR}/${model}"
    gcloud storage cp --recursive "${dest}/*" "${OUT_DIR}/${model}/"
    # Not needed at runtime
    rm -f "${OUT_DIR}/${model}/main.py" "${OUT_DIR}/${model}/xgboost_predictor-0.1.tar.gz" \
          "${OUT_DIR}/${model}/explanation_metadata.json"
done

# The exporter writes XGBoost 0.82's legacy binary format, which current XGBoost cannot
# read. Convert once with XGBoost 1.7.6 to JSON, which every later version reads.
echo "Converting model.bst -> model.json"
python3 -m venv /tmp/xgb176
/tmp/xgb176/bin/pip install -q "xgboost==1.7.6" "numpy<2"
/tmp/xgb176/bin/python - "$OUT_DIR" <<'PY'
import glob, os, sys, xgboost as xgb
for d in sorted(glob.glob(os.path.join(sys.argv[1], "model_fire_*"))):
    b = xgb.Booster(model_file=os.path.join(d, "model.bst"))
    b.save_model(os.path.join(d, "model.json"))
    print("converted", d)
PY

echo
echo "Done. Files in ${OUT_DIR}:"
du -sh "${OUT_DIR}"/model_fire_*
echo "Next: git add functions/download/models && git commit -m 'Update models' && git push"
