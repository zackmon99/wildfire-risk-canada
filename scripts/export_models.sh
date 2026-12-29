#!/bin/bash
# =============================================================================
# Export the three trained BigQuery ML models (XGBoost Booster format) and copy
# them into ./models so they can be committed to the repo.
# Run once by whoever trained the models. Needs bigquery.models.export and
# storage write access on the bucket.
# Usage:  ./scripts/export_models.sh
# =============================================================================

set -e

PROJECT_ID="${PROJECT_ID:-wildfire-507219}"
BUCKET="${BUCKET:-wildfire-fire-weather-raw}"
FEATURES_DATASET="${FEATURES_DATASET:-wildfire_features}"
LOCATION="${LOCATION:-northamerica-northeast1}"
OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/models"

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
done

echo
echo "Done. Files in ${OUT_DIR}:"
du -sh "${OUT_DIR}"/model_fire_* 
echo "Next: git add models && git commit -m 'Add exported models' && git push"
