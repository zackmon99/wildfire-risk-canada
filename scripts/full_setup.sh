#!/bin/bash
# =============================================================================
# Wildfire data full setup (idempotent -- safe to re-run; markers skip finished steps)
#   1. GCS bucket           5. NFDB fire points (full national dataset)
#   2. BigQuery dataset     6. Historical FWI bulk files (2000s, 2010s, 2020s)
#   3. Tables               7. Daily FWI file catch-up
#   4. Station metadata     8. Verification
# Usage:  ./scripts/full_setup.sh
#         SKIP_HISTORY=1 ./scripts/full_setup.sh   # pre-trained models only: skips steps 5-6
#                                          # (NFDB fires and the 2000-2024 bulk FWI files, ~1.4 GB)
# Requires: gcloud + bq authenticated, curl, unzip. Run from Cloud Shell or a machine with them.
# =============================================================================

set -e  # exit on error

PROJECT_ID="${PROJECT_ID:-wildfire-507219}"
BUCKET="${BUCKET:-wildfire-fire-weather-raw}"
DATASET="${DATASET:-wildfire_raw}"
LOCATION="${LOCATION:-northamerica-northeast1}"
CWFIS_BASE="https://cwfis.cfs.nrcan.gc.ca/downloads"
STATIONS_YEAR="${STATIONS_YEAR:-$(date +%Y)}"   # file name carries the year: cwfis_allstn<YEAR>.csv

# The /current/ daily files start 2025-07-09 (the 2020s bulk file ends Jan 2025).
DAILY_START="${DAILY_START:-20250709}"
DAILY_END=$(date -d "yesterday" +%Y%m%d)
SKIP_HISTORY="${SKIP_HISTORY:-0}"

gcloud config set project "$PROJECT_ID" > /dev/null

echo "=============================================="
echo "Wildfire Data Full Setup"
echo "Project:  $PROJECT_ID"
echo "Bucket:   gs://$BUCKET"
echo "Dataset:  $DATASET"
echo "Daily range: $DAILY_START to $DAILY_END"
echo "=============================================="

# -- 1. Create GCS bucket -----------------------------------------------------
echo ""
echo "Step 1: Creating GCS bucket..."
if gcloud storage ls "gs://$BUCKET" > /dev/null 2>&1; then
    echo "Bucket already exists -- skipping"
else
    gcloud storage buckets create "gs://$BUCKET" \
        --location=$LOCATION
    echo "Bucket created"
fi

# -- 2. Create BigQuery dataset -----------------------------------------------
echo ""
echo "Step 2: Creating BigQuery dataset..."
if bq ls "$DATASET" > /dev/null 2>&1; then
    echo "Dataset already exists -- skipping"
else
    bq mk --location=$LOCATION "$DATASET"
    echo "Dataset created"
fi

# -- 3. Create BigQuery tables with explicit schema ---------------------------
# fwi_observations needs an explicit schema: autodetect infers INT64 for wdir/calcstatus/rndays
# from the bulk files and then breaks the daily-file inserts.
echo ""
echo "Step 3: Creating BigQuery tables..."

bq show "$DATASET.fwi_observations" > /dev/null 2>&1 || bq mk \
    --location=$LOCATION \
    --schema='aes:STRING,wmo:INTEGER,rep_date:TIMESTAMP,temp:FLOAT,td:FLOAT,rh:FLOAT,ws:FLOAT,wg:FLOAT,wdir:FLOAT,pres:FLOAT,vis:FLOAT,precip:FLOAT,rndays:FLOAT,sog:FLOAT,ffmc:FLOAT,dmc:FLOAT,dc:FLOAT,bui:FLOAT,isi:FLOAT,fwi:FLOAT,dsr:FLOAT,opts:STRING,calcstatus:STRING' \
    "$DATASET.fwi_observations"

bq show "$DATASET.stations" > /dev/null 2>&1 || bq mk \
    --location=$LOCATION \
    "$DATASET.stations"

bq show "$DATASET.fire_points" > /dev/null 2>&1 || bq mk \
    --location=$LOCATION \
    "$DATASET.fire_points"

echo "Tables created"

# -- 4. Download and load stations --------------------------------------------
echo ""
echo "Step 4: Downloading and loading stations..."
marker="gs://$BUCKET/markers/stations_setup.marker"
if gcloud storage ls "$marker" > /dev/null 2>&1; then
    echo "Stations already loaded -- skipping"
else
    curl -sf -o cwfis_allstn.csv \
        -H "User-Agent: Mozilla/5.0" \
        -H "Referer: https://cwfis.cfs.nrcan.gc.ca/datamart/download/nfdbpnt" \
        "$CWFIS_BASE/fwi_obs/cwfis_allstn${STATIONS_YEAR}.csv" \
    || { echo "Could not download cwfis_allstn${STATIONS_YEAR}.csv -- set STATIONS_YEAR to the latest published year"; exit 1; }

    gcloud storage cp cwfis_allstn.csv "gs://$BUCKET/latest/stations/cwfis_allstn.csv"

    bq load \
        --source_format=CSV \
        --autodetect \
        --skip_leading_rows=1 \
        --location=$LOCATION \
        --replace \
        "$DATASET.stations" \
        "gs://$BUCKET/latest/stations/cwfis_allstn.csv"

    echo "done" | gcloud storage cp - "$marker"
    rm -f cwfis_allstn.csv
    echo "Stations loaded"
fi

if [ "$SKIP_HISTORY" = "1" ]; then
    echo ""
    echo "Steps 5-6 skipped (SKIP_HISTORY=1): no NFDB fires or bulk FWI history loaded"
else

# -- 5. Download and load NFDB fire points (full national dataset) ------------
# NFDB_point_large_fires_txt.zip is BC only -- use NFDB_point_txt.zip.
echo ""
echo "Step 5: Downloading and loading NFDB fire points..."
marker="gs://$BUCKET/markers/nfdb_setup.marker"
if gcloud storage ls "$marker" > /dev/null 2>&1; then
    echo "NFDB already loaded -- skipping"
else
    curl -s -o NFDB_point_txt.zip \
        -H "User-Agent: Mozilla/5.0" \
        -H "Referer: https://cwfis.cfs.nrcan.gc.ca/datamart/download/nfdbpnt" \
        "$CWFIS_BASE/nfdb/fire_pnt/current_version/NFDB_point_txt.zip"

    unzip -o NFDB_point_txt.zip "*.txt" -d nfdb_full
    txt_file=$(ls nfdb_full/*.txt | grep -v ".xml" | head -1)

    echo "Extracted: $txt_file"
    head -1 "$txt_file"

    gcloud storage cp "$txt_file" \
        "gs://$BUCKET/latest/nfdb/NFDB_point_full.csv"

    bq load \
        --source_format=CSV \
        --autodetect \
        --skip_leading_rows=1 \
        --location=$LOCATION \
        --replace \
        "$DATASET.fire_points" \
        "gs://$BUCKET/latest/nfdb/NFDB_point_full.csv"

    echo "done" | gcloud storage cp - "$marker"
    # Same marker the daily function checks, so it does not re-download NFDB this year.
    echo "done" | gcloud storage cp - "gs://$BUCKET/markers/nfdb_$(date +%Y).marker"
    rm -f NFDB_point_txt.zip
    rm -rf nfdb_full
    echo "NFDB fire points loaded"
fi

# -- 6. Download and load historical FWI bulk files ---------------------------
# Bulk files are loaded into the pre-created table (explicit schema, no autodetect).
echo ""
echo "Step 6: Downloading historical FWI bulk files..."

first_load=true
for decade in cwfis_fwi2000s cwfis_fwi2010s cwfis_fwi2020s; do
    marker="gs://$BUCKET/markers/${decade}_setup.marker"
    if gcloud storage ls "$marker" > /dev/null 2>&1; then
        echo "$decade already loaded -- skipping"
        first_load=false
        continue
    fi

    echo "Downloading $decade.csv..."
    curl -s -o "${decade}.csv" \
        -H "User-Agent: Mozilla/5.0" \
        -H "Referer: https://cwfis.cfs.nrcan.gc.ca/datamart/download/nfdbpnt" \
        "$CWFIS_BASE/fwi_obs/${decade}.csv"

    size=$(stat -c %s "${decade}.csv" 2>/dev/null || echo 0)
    if [ "$size" -lt 1000 ]; then
        echo "WARNING: ${decade}.csv is only $size bytes, so CWFIS is not serving it any more."
        echo "         Content: $(head -c 200 "${decade}.csv")"
        echo "         Skipping it (no marker written, so a later run retries it)."
        rm -f "${decade}.csv"
        continue
    fi

    gcloud storage cp "${decade}.csv" "gs://$BUCKET/latest/fwi_obs/"

    if [ "$first_load" = true ]; then
        replace_flag="--replace"
        first_load=false
    else
        replace_flag="--noreplace"
    fi

    bq load \
        --source_format=CSV \
        --skip_leading_rows=1 \
        --location=$LOCATION \
        $replace_flag \
        "$DATASET.fwi_observations" \
        "gs://$BUCKET/latest/fwi_obs/${decade}.csv"

    echo "done" | gcloud storage cp - "$marker"
    rm -f "${decade}.csv"
    echo "$decade loaded"
done

fi

# -- 7. Daily file catch-up ---------------------------------------------------
echo ""
echo "Step 7: Daily FWI catch-up from $DAILY_START to $DAILY_END..."
DAILY_START="$DAILY_START" DAILY_END="$DAILY_END" \
PROJECT_ID="$PROJECT_ID" BUCKET="$BUCKET" DATASET="$DATASET" LOCATION="$LOCATION" \
    "$(dirname "$0")/daily_catchup.sh"

# -- 8. Final verification ----------------------------------------------------
echo ""
echo "Step 8: Verifying row counts..."
bq query --location=$LOCATION --use_legacy_sql=false \
"SELECT 'stations' as table_name, COUNT(*) as row_count,
    CAST(NULL AS STRING) as earliest, CAST(NULL AS STRING) as latest
 FROM \`$PROJECT_ID.$DATASET.stations\`
 UNION ALL
 SELECT 'fire_points', COUNT(*),
    CAST(MIN(REP_DATE) AS STRING), CAST(MAX(REP_DATE) AS STRING)
 FROM \`$PROJECT_ID.$DATASET.fire_points\`
 UNION ALL
 SELECT 'fwi_observations', COUNT(*),
    CAST(MIN(rep_date) AS STRING), CAST(MAX(rep_date) AS STRING)
 FROM \`$PROJECT_ID.$DATASET.fwi_observations\`"

echo ""
echo "Agency coverage check (2000-2024)..."
bq query --location=$LOCATION --use_legacy_sql=false \
"SELECT
    YEAR,
    COUNT(*) as fire_count,
    COUNT(DISTINCT SRC_AGENCY) as agency_count,
    STRING_AGG(DISTINCT SRC_AGENCY ORDER BY SRC_AGENCY LIMIT 10) as agencies
FROM \`$PROJECT_ID.$DATASET.fire_points\`
WHERE YEAR BETWEEN 2000 AND 2024
GROUP BY YEAR
ORDER BY YEAR"

echo ""
echo "Setup complete"
