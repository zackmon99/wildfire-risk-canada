# Canada Wildfire Risk Prediction

End-to-end wildfire risk prediction for Canada on Google Cloud. Every day it pulls fire weather observations from the Canadian Wildland Fire Information System (CWFIS), scores every weather station with three boosted-tree models (pre-trained models are included, or you can train your own in BigQuery ML), and serves the result on a public map.

Each model answers one question per weather station: **will a large fire (>= 200 ha) start within 150 km of this station exactly 1, 3 or 7 days from now?**

```
CWFIS (stations, FWI observations, NFDB fires)
        |
        v   Cloud Scheduler, daily 14:00 UTC
Cloud Run function  wildfire-data-download
        |   download -> GCS -> BigQuery (incremental, marker files)
        |   score with 3 models (pre-trained in models/, or BigQuery ML) -> wildfire_features.predictions_latest
        |   GET /refresh-cache
        v
Cloud Run service  wildfire-api   (Flask: dashboard + JSON API)
        |   reads gs://BUCKET/cache/predictions_latest.json  (no BigQuery per page view)
        v
Leaflet dashboard: one map per model, risk overlay, clickable stations
```

## Repository layout

| Path | What it is |
|---|---|
| `scripts/full_setup.sh` | One-time (re-runnable) build of the bucket, `wildfire_raw` dataset, tables and all history |
| `scripts/daily_catchup.sh` | Backfills daily FWI files; use it to fill any day the function missed |
| `sql/01_ml_dataset.sql` | Station-day feature table (lags 1-7, rolling means, rain features) |
| `sql/02_*.sql` | Adds the "fire in exactly N days" labels (run in order) |
| `sql/03_ml_test.sql` | 2023-2024 holdout table |
| `sql/04_*.sql` | Trains the three boosted-tree models (billed, run one at a time) |
| `sql/05_evaluate_models.sql` | Test-set metrics and precision/recall by threshold |
| `functions/download/` | Daily pipeline (Cloud Run function), `scoring.py` and the prediction SQL |
| `functions/download/models/` | The three pre-trained models (XGBoost JSON plus encoding files), so you can skip training |
| `scripts/export_models.sh` | Exports models you trained in BigQuery ML into `functions/download/models/` |
| `api/` | Dashboard + API (Cloud Run service), `static/wildfire_dashboard.html` |

## Prerequisites

- A Google Cloud project with billing enabled
- `gcloud` and `bq` authenticated as a project owner or editor (Cloud Shell works and is the easiest)
- `curl`, `unzip` and GNU `date` (all present in Cloud Shell)

## Deploy

Every command assumes you run it from the repository root.

### 0. Set variables

```bash
export PROJECT_ID=wildfire-507219              # CHANGE: your Google Cloud project ID
export REGION=northamerica-northeast1          # optional: any BigQuery/Cloud Run region
export BUCKET=wildfire-fire-weather-raw        # CHANGE: bucket names are global, so pick a unique one
export SA=wildfire-data-download               # leave as is: name of the service account created in step 1
export SA_EMAIL=$SA@$PROJECT_ID.iam.gserviceaccount.com   # derived, do not edit

gcloud config set project $PROJECT_ID
```

`SA` is the name of a service account (a robot identity with limited permissions) that step 1 creates. The daily function and the scheduler run as it, so nobody's personal login is involved. It is only a label: you can keep the default or choose any name of 6-30 lowercase letters, digits and hyphens. You do not need to create anything yourself before step 1.

The SQL files and defaults contain the original project ID and bucket name. If you use different ones, replace them everywhere first:

```bash
grep -rl "wildfire-507219" . --exclude-dir=.git | xargs -r sed -i "s/wildfire-507219/$PROJECT_ID/g"
grep -rl "wildfire-fire-weather-raw" . --exclude-dir=.git | xargs -r sed -i "s/wildfire-fire-weather-raw/$BUCKET/g"
```

### 1. Enable APIs and create the service account

```bash
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com \
    bigquery.googleapis.com storage.googleapis.com cloudscheduler.googleapis.com

gcloud iam service-accounts create $SA --display-name "Wildfire pipeline"

for ROLE in roles/bigquery.dataEditor roles/bigquery.jobUser; do
  gcloud projects add-iam-policy-binding $PROJECT_ID \
      --member="serviceAccount:$SA_EMAIL" --role="$ROLE"
done
```

### 2. Create the data layer

Creates the bucket, the `wildfire_raw` dataset and tables, loads stations, the national fire database, 2000-2024 FWI history and the daily files. It is safe to re-run if it stops partway. Expect it to take a while.

**Using the pre-trained models (default)?** You only need the recent weather days, so skip the large history downloads (about 1.4 GB, the slowest part):

```bash
SKIP_HISTORY=1 ./scripts/full_setup.sh
```

**Retraining?** Run it without `SKIP_HISTORY` so the 2000-2024 history and fire records are loaded:

```bash
./scripts/full_setup.sh
```

Then, for either option:

```bash
gcloud storage buckets add-iam-policy-binding gs://$BUCKET \
    --member="serviceAccount:$SA_EMAIL" --role=roles/storage.objectAdmin

bq mk --location=$REGION wildfire_features
```

Check the final output of the script. After a full build (no `SKIP_HISTORY`) it showed about 2,839 stations, 448,523 fire points and about 12.96 million FWI rows. The agency check must list 12 or 13 agencies for every year from 2000. If it shows only `BC`, the wrong NFDB file was loaded (`NFDB_point_large_fires_txt.zip` is BC only; this repo uses `NFDB_point_txt.zip`).

### 3. Build the feature table and labels (only if you want to retrain)

The repository ships pre-trained models, so **you can skip steps 3 and 4** and go straight to step 5. Run them only to train your own models.

```bash
bq query --location=$REGION --use_legacy_sql=false < sql/01_ml_dataset.sql

for f in sql/02_a_*.sql sql/02_b_*.sql sql/02_c_*.sql sql/02_d_*.sql; do
  echo "Running $f"; bq query --location=$REGION --use_legacy_sql=false < $f
done

bq query --location=$REGION --use_legacy_sql=false < sql/02_e_verify_labels.sql
```

Expected: about 7,105,769 rows and about 46,812 / 46,097 / 45,062 positives (roughly 0.65%) for the 1, 3 and 7 day labels.

`01_ml_dataset.sql` also writes older "within N days" label columns. The models do not use them.

### 4. Train and evaluate the models (only if you want to retrain)

BigQuery ML boosted trees run on Vertex AI and are billed. An earlier 100-iteration run cost about $31 per model. These use 50 iterations with early stopping. Check your budget first.

```bash
bq query --location=$REGION --use_legacy_sql=false < sql/04_a_model_1day.sql
bq query --location=$REGION --use_legacy_sql=false < sql/04_b_model_3day.sql
bq query --location=$REGION --use_legacy_sql=false < sql/04_c_model_7day.sql

bq query --location=$REGION --use_legacy_sql=false < sql/03_ml_test.sql
```

Run the queries in `sql/05_evaluate_models.sql` in the BigQuery console to see test metrics.

Split: train 2000-2020, validate 2021-2022, test 2023-2024 (never seen in training).

The function uses the pre-trained models unless you tell it otherwise. After training your own, set `MODEL_SOURCE=bqml` in step 6 (or later with `gcloud run services update wildfire-data-download --region $REGION --update-env-vars MODEL_SOURCE=bqml`).

### 5. Deploy the API and dashboard

The API deploys first because the function needs its URL. Pick a long random secret; both services must use the same value.

```bash
export REFRESH_SECRET=$(openssl rand -hex 24)
echo "$REFRESH_SECRET"          # save this somewhere safe

gcloud run deploy wildfire-api --source ./api --region $REGION \
    --allow-unauthenticated --service-account $SA_EMAIL \
    --set-env-vars "PROJECT_ID=$PROJECT_ID,BUCKET_NAME=$BUCKET,REFRESH_SECRET=$REFRESH_SECRET"

export API_URL=$(gcloud run services describe wildfire-api --region $REGION --format='value(status.url)')
export PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format='value(projectNumber)')

# CORS: only the service's own origin may read API responses (Cloud Run has two URL forms)
gcloud run services update wildfire-api --region $REGION \
    --update-env-vars "^@^ALLOWED_ORIGINS=$API_URL,https://wildfire-api-$PROJECT_NUMBER.$REGION.run.app"
```

### 6. Deploy the daily function

```bash
export MODEL_SOURCE=pretrained     # or bqml, if you trained your own models in step 4

gcloud run deploy wildfire-data-download --source ./functions/download \
    --function download_to_gcs --base-image python312 --region $REGION \
    --no-allow-unauthenticated --service-account $SA_EMAIL \
    --memory 2Gi --timeout 3600 \
    --set-env-vars "PROJECT_ID=$PROJECT_ID,BUCKET_NAME=$BUCKET,API_URL=$API_URL,REFRESH_SECRET=$REFRESH_SECRET,MODEL_SOURCE=$MODEL_SOURCE"
```

### 7. Schedule it

```bash
export FUNC_URL=$(gcloud run services describe wildfire-data-download --region $REGION --format='value(status.url)')

gcloud run services add-iam-policy-binding wildfire-data-download --region $REGION \
    --member="serviceAccount:$SA_EMAIL" --role=roles/run.invoker

gcloud scheduler jobs create http fire-weather-daily-download \
    --schedule "0 14 * * *" --uri "$FUNC_URL" --http-method POST \
    --location $REGION --attempt-deadline 30m \
    --oidc-service-account-email $SA_EMAIL --oidc-token-audience "$FUNC_URL"
```

### 8. First run and verification

```bash
gcloud scheduler jobs run fire-weather-daily-download --location $REGION
gcloud run services logs read wildfire-data-download --region $REGION --limit 50
```

A healthy run logs: stations skipped or loaded, NFDB skipped or loaded, the FWI day loaded (or skipped), `Scoring N stations` (pre-trained models), `Predictions complete`, then `Cache refresh triggered: 200`.

```bash
gcloud storage ls -l gs://$BUCKET/cache/                 # predictions_latest.json, a few hundred KB
echo $API_URL                                            # open this in a browser

# CORS check: own origin gets the header, a foreign origin does not
curl -sI -H "Origin: $API_URL" $API_URL/predictions | grep -i access-control-allow-origin
curl -sI -H "Origin: https://evil.example" $API_URL/predictions | grep -i access-control-allow-origin || echo "no CORS header (expected)"
```

The dashboard loads from the cache, so page views cost no BigQuery queries. If the daily load finds no new FWI file (for example in winter), predictions are rebuilt from the latest day already in BigQuery.

## Day-to-day operations

| Task | Command |
|---|---|
| Run the pipeline now | `gcloud scheduler jobs run fire-weather-daily-download --location $REGION` |
| Backfill missed days | `DAILY_START=20260301 DAILY_END=20260310 ./scripts/daily_catchup.sh` |
| Redeploy API after editing the dashboard | repeat the `gcloud run deploy wildfire-api --source ./api ...` command; env vars are kept |
| Redeploy the function | repeat the `gcloud run deploy wildfire-data-download ...` command |
| Change heatmap or overlay look | edit `api/static/wildfire_dashboard.html`, then redeploy the API |
| Retrain | rerun `sql/04_*.sql`, then `gcloud run services update wildfire-data-download --region $REGION --update-env-vars MODEL_SOURCE=bqml` |
| Publish your retrained models in the repo | `./scripts/export_models.sh`, then commit `functions/download/models/` and set `MODEL_SOURCE=pretrained` |

Markers in `gs://$BUCKET/markers/` record what is already loaded. Delete one to force that item to reload.

## Model results (test set 2023-2024)

| Model | ROC-AUC | Recall | Precision | F1 |
|---|---|---|---|---|
| 1 day | 0.906 | 0.904 | 0.045 | 0.086 |
| 3 day | 0.896 | 0.899 | 0.043 | 0.081 |
| 7 day | 0.887 | 0.885 | 0.040 | 0.076 |

Large fires are about 0.65% of station-days. Models use `auto_class_weights`, which pushes recall up and precision down (about 6x the base rate).

## Known limitations

- **Scores are relative risk, not literal probabilities.** Class weighting inflates them well above the 0.65% base rate. Risk tiers are cut on the 3-day score (0.05 / 0.15 / 0.30 / 0.50) and are not calibrated.
- **Station coverage.** CWFIS includes US border stations and Arctic stations (Nunavut, northern NT) whose predictions are not meaningful; filtering them out is a reasonable next step.
- **2025 FWI history has gaps.** The 2020s bulk file ends in January 2025 and the daily folder only has a few 2025 files, so 2025 is excluded from training. Models train on 2000-2024.
- **Daily loader takes yesterday only.** A failed run leaves a gap until you run `daily_catchup.sh`.
- **Stations file name carries the year** (`cwfis_allstn2026.csv`). The function tries the current year and then the previous one; `full_setup.sh` uses `STATIONS_YEAR`.

## Ideas for version 2

Lightning climatology, NDVI vegetation dryness, historical fire frequency per station, weather forecast inputs, road and population density as ignition proxies, ENSO, topography.

## Data sources

Canadian Wildland Fire Information System (Natural Resources Canada): station FWI observations, station metadata and the Canadian National Fire Database point data. Check CWFIS terms before redistributing the data.
