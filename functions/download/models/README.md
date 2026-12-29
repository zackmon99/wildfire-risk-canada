# Pre-trained models

Three boosted-tree classifiers trained in BigQuery ML (50 iterations, early stopping,
train 2000-2020, validate 2021-2022) and exported in XGBoost format:

| Folder | Question it answers |
|---|---|
| `model_fire_1day` | Large fire (>= 200 ha) within 150 km exactly 1 day ahead |
| `model_fire_3day` | ... exactly 3 days ahead |
| `model_fire_7day` | ... exactly 7 days ahead |

Each folder has `model.json` (used at runtime), `model.bst` (original export, XGBoost 0.82
legacy binary) and `assets/` (feature list with training means, and the province vocabulary).
`scoring.py` reads them. The 97 input columns are listed in `assets/model_metadata.json`.

Scores are relative risk, not literal probabilities: training used `auto_class_weights`, so
they run high. Use them to rank stations.

To replace these with models you retrained: `./scripts/export_models.sh`.
