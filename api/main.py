"""Dashboard + JSON API served from one Cloud Run service.

/              dashboard (static/wildfire_dashboard.html)
/predictions   cached predictions JSON (read from GCS; BigQuery only on a cache miss)
/refresh-cache rebuilds the GCS cache from BigQuery; protected by the X-Refresh-Secret header
CORS: responses are only readable by browsers on ALLOWED_ORIGINS (the service's own URL).
"""
import hmac
import json
import os

from flask import Flask, abort, jsonify, request, send_from_directory
from google.cloud import bigquery, storage

app = Flask(__name__, static_folder="static")

PROJECT_ID = os.environ.get("PROJECT_ID", "wildfire-507219")
BUCKET_NAME = os.environ.get("BUCKET_NAME", "wildfire-fire-weather-raw").strip()
CACHE_BLOB = "cache/predictions_latest.json"
REFRESH_SECRET = os.environ.get("REFRESH_SECRET", "")
# Comma-separated origins allowed to read API responses, e.g. https://wildfire-api-xxxx.a.run.app
ALLOWED_ORIGINS = {
    o.strip() for o in os.environ.get("ALLOWED_ORIGINS", "").split(",") if o.strip()
} | {"http://localhost:8080", "http://127.0.0.1:8080"}

BQ_CLIENT = bigquery.Client(project=PROJECT_ID)
GCS_CLIENT = storage.Client()


def get_cached_predictions():
    blob = GCS_CLIENT.bucket(BUCKET_NAME).blob(CACHE_BLOB)
    if not blob.exists():
        return None
    return json.loads(blob.download_as_text())


def refresh_cache():
    """Query BigQuery once and write the result to the GCS cache."""
    query = f"""
        SELECT wmo, name, prov, lat, lon,
               CAST(prediction_date AS STRING) AS prediction_date,
               fwi, temp, rh, ws, precip,
               prob_fire_1day, prob_fire_3day, prob_fire_7day, risk_tier
        FROM `{PROJECT_ID}.wildfire_features.predictions_latest`
        WHERE lat IS NOT NULL AND lon IS NOT NULL
    """
    data = [dict(row) for row in BQ_CLIENT.query(query).result()]
    GCS_CLIENT.bucket(BUCKET_NAME).blob(CACHE_BLOB).upload_from_string(
        json.dumps(data), content_type="application/json"
    )
    print(f"Cache refreshed -- {len(data)} stations written to GCS")
    return data


@app.after_request
def add_cors_headers(response):
    origin = request.headers.get("Origin", "")
    if origin and origin in ALLOWED_ORIGINS:
        response.headers["Access-Control-Allow-Origin"] = origin
        response.headers["Access-Control-Allow-Methods"] = "GET, OPTIONS"
        response.headers["Access-Control-Allow-Headers"] = "Content-Type"
        response.headers["Vary"] = "Origin"
    return response


@app.route("/predictions")
def predictions():
    data = get_cached_predictions()
    if data is None:
        print("Cache miss -- querying BigQuery")
        data = refresh_cache()
    return jsonify(data)


@app.route("/refresh-cache")
def refresh_cache_endpoint():
    secret = request.headers.get("X-Refresh-Secret", "")
    if not REFRESH_SECRET or not hmac.compare_digest(secret, REFRESH_SECRET):
        abort(403)
    data = refresh_cache()
    return jsonify({"status": "ok", "stations": len(data)})


@app.route("/")
def dashboard():
    return send_from_directory("static", "wildfire_dashboard.html")


@app.route("/health")
def health():
    return "OK", 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8080)))
