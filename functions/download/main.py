"""Daily pipeline: CWFIS data -> GCS -> BigQuery -> predictions -> API cache refresh.

Entry point: download_to_gcs (HTTP). Triggered once a day by Cloud Scheduler.

Idempotent: every download is guarded by a marker object in gs://BUCKET/markers/, so
re-running the function never reloads data that is already in BigQuery.
"""
import io
import os
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

import requests
from google.cloud import bigquery, storage

PROJECT_ID = os.environ.get("PROJECT_ID", "wildfire-507219")
BUCKET_NAME = os.environ.get("BUCKET_NAME", "wildfire-fire-weather-raw").strip()
DATASET = os.environ.get("RAW_DATASET", "wildfire_raw")
LOCATION = os.environ.get("BQ_LOCATION", "northamerica-northeast1")
API_URL = os.environ.get("API_URL", "").rstrip("/")          # e.g. https://wildfire-api-xxxx.a.run.app
REFRESH_SECRET = os.environ.get("REFRESH_SECRET", "")        # must match the API's REFRESH_SECRET

CWFIS_BASE = "https://cwfis.cfs.nrcan.gc.ca/downloads"
HEADERS = {
    "User-Agent": "Mozilla/5.0",
    "Referer": "https://cwfis.cfs.nrcan.gc.ca/datamart/download/nfdbpnt",
}

# Daily files are all-STRING in staging (they have padded whitespace and " NULL" strings),
# then SAFE_CAST into fwi_observations. Daily files have no `vis` or `rndays` column.
STAGING_SCHEMA = [
    "NAME", "AGENCY", "AES", "WMO", "REPDATE", "TEMP", "TD", "RH", "WS", "WG", "WDIR",
    "PRES", "PRECIP", "SOG", "FFMC", "DMC", "DC", "BUI", "ISI", "FWI", "DSR", "OPTS", "CALCSTATUS",
]

# MODEL_SOURCE=pretrained (default): score with the exported models in ./models (no BigQuery ML
# models needed). MODEL_SOURCE=bqml: use models you trained yourself with sql/04_*.sql.
MODEL_SOURCE = os.environ.get("MODEL_SOURCE", "pretrained").strip().lower()
FEATURES_DATASET = os.environ.get("FEATURES_DATASET", "wildfire_features")

HERE = Path(__file__).parent
PREDICTIONS_SQL = HERE / "predictions.sql"
FEATURES_SQL = HERE / "predictions_features.sql"
PRETRAINED_SQL = HERE / "predictions_pretrained.sql"


# ── helpers ───────────────────────────────────────────────────────────────────
def download_url(url):
    response = requests.get(url, headers=HEADERS, timeout=300)
    if response.status_code != 200:
        print(f"Failed: {url} -- status {response.status_code}")
        return None
    return response


def upload_to_gcs(bucket, content, gcs_path, timestamp):
    if isinstance(content, str):
        content = content.encode("utf-8")
    for path in (f"{timestamp}/{gcs_path}", f"latest/{gcs_path}"):
        bucket.blob(path).upload_from_string(content)
        print(f"Uploaded to gs://{BUCKET_NAME}/{path}")


def extract_zip(content, target_ext):
    with zipfile.ZipFile(io.BytesIO(content)) as z:
        for name in z.namelist():
            if name.endswith(target_ext) and not name.endswith(".xml"):
                print(f"Extracting {name} from zip")
                return z.read(name)
    print(f"No {target_ext} file found in zip")
    return None


def marker_exists(bucket, path):
    return bucket.blob(path).exists()


def write_marker(bucket, path, text="done"):
    bucket.blob(path).upload_from_string(text)


def load_csv_replace(bq_client, gcs_uri, table_id):
    """Replace a table from a CSV in GCS with schema autodetect (stations, fire_points)."""
    table_ref = f"{PROJECT_ID}.{DATASET}.{table_id}"
    job_config = bigquery.LoadJobConfig(
        source_format=bigquery.SourceFormat.CSV,
        skip_leading_rows=1,
        autodetect=True,
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
    )
    print(f"Loading {gcs_uri} into {table_ref}...")
    bq_client.load_table_from_uri(gcs_uri, table_ref, job_config=job_config).result()
    print(f"Loaded {bq_client.get_table(table_ref).num_rows} rows into {table_ref}")


# ── stations ──────────────────────────────────────────────────────────────────
def refresh_stations(bq_client, bucket, today, timestamp):
    marker = f"markers/stations_{timestamp}.marker"
    if marker_exists(bucket, marker):
        print("Stations already loaded today -- skipping")
        return
    # The file name carries the year (cwfis_allstn2026.csv); fall back a year around New Year.
    for year in (today.year, today.year - 1):
        name = f"cwfis_allstn{year}.csv"
        print(f"Downloading stations {name}...")
        response = download_url(f"{CWFIS_BASE}/fwi_obs/{name}")
        if response:
            upload_to_gcs(bucket, response.content, "stations/cwfis_allstn.csv", timestamp)
            load_csv_replace(bq_client, f"gs://{BUCKET_NAME}/latest/stations/cwfis_allstn.csv", "stations")
            write_marker(bucket, marker)
            return
    print("Could not download a stations file")


# ── NFDB fire points (full national dataset, refreshed once a year) ───────────
def refresh_nfdb(bq_client, bucket, today, timestamp):
    marker = f"markers/nfdb_{today.year}.marker"
    if marker_exists(bucket, marker):
        print(f"NFDB already loaded to BQ for {today.year} -- skipping")
        return
    print("Downloading NFDB fire points...")
    # NFDB_point_txt.zip is the national file. NFDB_point_large_fires_txt.zip is BC only.
    response = download_url(f"{CWFIS_BASE}/nfdb/fire_pnt/current_version/NFDB_point_txt.zip")
    if not response or response.content[:4] != b"PK\x03\x04":
        print("NFDB download failed or is not a zip")
        return
    content = extract_zip(response.content, ".txt")
    if content is None:
        return
    upload_to_gcs(bucket, content, "nfdb/NFDB_point_full.csv", timestamp)
    load_csv_replace(bq_client, f"gs://{BUCKET_NAME}/latest/nfdb/NFDB_point_full.csv", "fire_points")
    write_marker(bucket, marker)


# ── daily FWI observations (yesterday only) ───────────────────────────────────
INSERT_SQL = """
INSERT INTO `{p}.{d}.fwi_observations`
(aes, wmo, rep_date, temp, td, rh, ws, wg, wdir, pres, vis, precip, rndays, sog,
 ffmc, dmc, dc, bui, isi, fwi, dsr, opts, calcstatus)
SELECT
    TRIM(AES),
    SAFE_CAST(TRIM(WMO) AS INT64),
    PARSE_TIMESTAMP('%Y%m%d', TRIM(REPDATE)),
    SAFE_CAST(TRIM(TEMP) AS FLOAT64),
    SAFE_CAST(TRIM(TD) AS FLOAT64),
    SAFE_CAST(TRIM(RH) AS FLOAT64),
    SAFE_CAST(TRIM(WS) AS FLOAT64),
    SAFE_CAST(TRIM(WG) AS FLOAT64),
    SAFE_CAST(TRIM(WDIR) AS FLOAT64),
    SAFE_CAST(TRIM(PRES) AS FLOAT64),
    NULL,
    SAFE_CAST(TRIM(PRECIP) AS FLOAT64),
    NULL,
    SAFE_CAST(TRIM(SOG) AS FLOAT64),
    SAFE_CAST(TRIM(FFMC) AS FLOAT64),
    SAFE_CAST(TRIM(DMC) AS FLOAT64),
    SAFE_CAST(TRIM(DC) AS FLOAT64),
    SAFE_CAST(TRIM(BUI) AS FLOAT64),
    SAFE_CAST(TRIM(ISI) AS FLOAT64),
    SAFE_CAST(TRIM(FWI) AS FLOAT64),
    SAFE_CAST(TRIM(DSR) AS FLOAT64),
    TRIM(OPTS),
    TRIM(CALCSTATUS)
FROM `{p}.{d}.fwi_daily_staging`
WHERE TRIM(WMO) != 'WMO'
  AND TRIM(REPDATE) != 'REPDATE'
"""


def load_daily_fwi(bq_client, bucket, day, timestamp):
    """Load one daily CWFIS file (day = 'YYYYMMDD') into fwi_observations."""
    fname = f"cwfis_fwi_{day}.csv"
    marker = f"markers/current/{fname}.marker"
    if marker_exists(bucket, marker):
        print(f"FWI {day} already loaded -- skipping")
        return False

    print(f"Downloading FWI for {day}...")
    response = download_url(f"{CWFIS_BASE}/fwi_obs/current/{fname}")
    if response is None:
        return False  # not published (yet); no marker so a later run can retry

    text = response.content.decode("utf-8", errors="replace")
    lines = text.splitlines()
    n_cols = len(lines[0].split(",")) if lines else 0
    if len(lines) <= 2 or n_cols < 23:
        # Placeholder files (7 lines, 1 column) are published on days without observations.
        print(f"Skipping {day} -- malformed file (lines={len(lines)}, cols={n_cols})")
        write_marker(bucket, marker, "skipped")
        return False

    upload_to_gcs(bucket, response.content, f"fwi_obs/current/{fname}", timestamp)

    staging = f"{PROJECT_ID}.{DATASET}.fwi_daily_staging"
    job_config = bigquery.LoadJobConfig(
        source_format=bigquery.SourceFormat.CSV,
        skip_leading_rows=2,          # two duplicate header rows
        max_bad_records=100,
        schema=[bigquery.SchemaField(c, "STRING") for c in STAGING_SCHEMA],
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
    )
    uri = f"gs://{BUCKET_NAME}/latest/fwi_obs/current/{fname}"
    print(f"Loading {uri} into staging table...")
    bq_client.load_table_from_uri(uri, staging, job_config=job_config).result()

    print(f"Inserting rows for {day} into fwi_observations...")
    bq_client.query(INSERT_SQL.format(p=PROJECT_ID, d=DATASET)).result()
    bq_client.delete_table(staging, not_found_ok=True)
    print("Staging table deleted")

    write_marker(bucket, marker)
    print(f"{day} loaded and marked")
    return True


# ── predictions + API cache ───────────────────────────────────────────────────
def run_predictions(bq_client):
    """Rebuild wildfire_features.predictions_latest from the newest FWI day."""
    print(f"Running predictions (MODEL_SOURCE={MODEL_SOURCE})...")
    if MODEL_SOURCE == "bqml":
        bq_client.query(PREDICTIONS_SQL.read_text()).result()
    elif MODEL_SOURCE == "pretrained":
        run_pretrained_predictions(bq_client)
    else:
        raise ValueError(f"MODEL_SOURCE must be 'pretrained' or 'bqml', got {MODEL_SOURCE!r}")
    print("Predictions complete -- table updated")


def run_pretrained_predictions(bq_client):
    """Score the latest day in Python, load the scores, then build predictions_latest in SQL."""
    import scoring  # imported here so MODEL_SOURCE=bqml does not need xgboost

    rows = [dict(r) for r in bq_client.query(FEATURES_SQL.read_text()).result()]
    print(f"Scoring {len(rows)} stations")
    if not rows:
        raise RuntimeError("No feature rows for the latest day -- nothing to score")
    scores = scoring.score(rows)
    records = [
        {"wmo": wmo, **{f"prob_{h}": p for h, p in by_h.items()}}
        for wmo, by_h in scores.items()
    ]
    table_id = f"{PROJECT_ID}.{FEATURES_DATASET}.predictions_scores"
    job = bq_client.load_table_from_json(
        records,
        table_id,
        job_config=bigquery.LoadJobConfig(
            schema=[
                bigquery.SchemaField("wmo", "INTEGER"),
                bigquery.SchemaField("prob_1day", "FLOAT"),
                bigquery.SchemaField("prob_3day", "FLOAT"),
                bigquery.SchemaField("prob_7day", "FLOAT"),
            ],
            write_disposition="WRITE_TRUNCATE",
        ),
    )
    job.result()
    bq_client.query(PRETRAINED_SQL.read_text()).result()


def refresh_api_cache():
    """Ask the API to rewrite its GCS cache from predictions_latest."""
    if not API_URL or not REFRESH_SECRET:
        print("API_URL or REFRESH_SECRET not set -- skipping cache refresh")
        return
    response = requests.get(
        f"{API_URL}/refresh-cache",
        headers={"X-Refresh-Secret": REFRESH_SECRET},
        timeout=120,
    )
    print(f"Cache refresh triggered: {response.status_code}")


# ── entry point ───────────────────────────────────────────────────────────────
def download_to_gcs(request):
    storage_client = storage.Client()
    bq_client = bigquery.Client(project=PROJECT_ID, location=LOCATION)
    bucket = storage_client.bucket(BUCKET_NAME)

    now = datetime.now(timezone.utc)
    today = now.date()
    timestamp = now.strftime("%Y%m%d")

    refresh_stations(bq_client, bucket, today, timestamp)
    refresh_nfdb(bq_client, bucket, today, timestamp)

    # Only yesterday's file: it is complete by the 14:00 UTC run. Use
    # scripts/daily_catchup.sh to backfill any day the function missed.
    yesterday = (today - timedelta(days=1)).strftime("%Y%m%d")
    load_daily_fwi(bq_client, bucket, yesterday, timestamp)

    run_predictions(bq_client)
    refresh_api_cache()
    return "Done", 200
