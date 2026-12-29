#!/bin/bash
# =============================================================================
# Backfill CWFIS daily FWI files (fwi_obs/current/cwfis_fwi_YYYYMMDD.csv) into BigQuery.
# Idempotent: a marker object per day means finished (or skipped) days are not repeated.
# Use it for the initial catch-up (called by full_setup.sh) and to fill any day the daily
# function missed.
# Usage:  DAILY_START=20260101 DAILY_END=20260131 ./scripts/daily_catchup.sh
# =============================================================================

set -e

PROJECT_ID="${PROJECT_ID:-wildfire-507219}"
BUCKET="${BUCKET:-wildfire-fire-weather-raw}"
DATASET="${DATASET:-wildfire_raw}"
LOCATION="${LOCATION:-northamerica-northeast1}"
CWFIS_BASE="https://cwfis.cfs.nrcan.gc.ca/downloads"
DAILY_START="${DAILY_START:-20250709}"
DAILY_END="${DAILY_END:-$(date -d "yesterday" +%Y%m%d)}"

current=$DAILY_START
while [ "$current" -le "$DAILY_END" ]; do
    marker="gs://$BUCKET/markers/current/cwfis_fwi_${current}.csv.marker"

    if gcloud storage ls "$marker" > /dev/null 2>&1; then
        echo "Already loaded $current -- skipping"
        current=$(date -d "${current} + 1 day" +%Y%m%d)
        continue
    fi

    url="$CWFIS_BASE/fwi_obs/current/cwfis_fwi_${current}.csv"
    echo "Processing $current..."
    curl -s -o "cwfis_fwi_${current}.csv" \
        -H "User-Agent: Mozilla/5.0" \
        -H "Referer: https://cwfis.cfs.nrcan.gc.ca/datamart/download/nfdbpnt" \
        "$url"

    line_count=$(wc -l < "cwfis_fwi_${current}.csv")
    col_count=$(head -1 "cwfis_fwi_${current}.csv" | tr ',' '\n' | wc -l)

    if [ "$line_count" -gt 2 ] && [ "$col_count" -ge 23 ]; then
        gcloud storage cp "cwfis_fwi_${current}.csv" \
            "gs://$BUCKET/latest/fwi_obs/current/"

        # Daily files: two header rows, all values loaded as STRING, then SAFE_CAST on insert.
        bq load \
            --source_format=CSV \
            --skip_leading_rows=2 \
            --location=$LOCATION \
            --replace \
            --max_bad_records=100 \
            --schema='NAME:STRING,AGENCY:STRING,AES:STRING,WMO:STRING,REPDATE:STRING,TEMP:STRING,TD:STRING,RH:STRING,WS:STRING,WG:STRING,WDIR:STRING,PRES:STRING,PRECIP:STRING,SOG:STRING,FFMC:STRING,DMC:STRING,DC:STRING,BUI:STRING,ISI:STRING,FWI:STRING,DSR:STRING,OPTS:STRING,CALCSTATUS:STRING' \
            "$DATASET.fwi_daily_staging" \
            "gs://$BUCKET/latest/fwi_obs/current/cwfis_fwi_${current}.csv"

        bq query --location=$LOCATION --use_legacy_sql=false \
            "INSERT INTO \`$PROJECT_ID.$DATASET.fwi_observations\`
             (aes, wmo, rep_date, temp, td, rh, ws, wg, wdir, pres, vis, precip, rndays, sog, ffmc, dmc, dc, bui, isi, fwi, dsr, opts, calcstatus)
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
                 NULL as vis,
                 SAFE_CAST(TRIM(PRECIP) AS FLOAT64),
                 NULL as rndays,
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
             FROM \`$PROJECT_ID.$DATASET.fwi_daily_staging\`
             WHERE TRIM(WMO) != 'WMO'
             AND TRIM(REPDATE) != 'REPDATE'"

        echo "done" | gcloud storage cp - "$marker"
        echo "Loaded $current"
    else
        echo "Skipping $current -- malformed file (lines=$line_count, cols=$col_count)"
        echo "skipped" | gcloud storage cp - "$marker"
    fi

    rm -f "cwfis_fwi_${current}.csv"
    current=$(date -d "${current} + 1 day" +%Y%m%d)
done

bq rm -f "$DATASET.fwi_daily_staging" 2>/dev/null || true
echo "Daily catch-up complete"
