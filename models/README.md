# Pre-trained models

This folder holds the three trained BigQuery ML boosted-tree models exported in
XGBoost Booster format (`model_fire_1day`, `model_fire_3day`, `model_fire_7day`),
so a deployer can skip the training cost.

Create or refresh the contents with:

    ./scripts/export_models.sh

Each subfolder contains `model.bst`, `assets/` (category encodings and
`model_metadata.json`) and the exporter's `main.py` and predictor package.

Retraining is always available: run `sql/04_*.sql` (see the main README, step 4).
