-- predictions.sql
-- Rebuilds wildfire_features.predictions_latest from the most recent FWI day.
-- Read and executed by functions/download/main.py after each daily load.
-- Lags and rolling means are computed from the last 9 days (latest day minus 8 days).

CREATE OR REPLACE TABLE `wildfire-507219.wildfire_features.predictions_latest` AS

WITH

latest_date AS (
    SELECT MAX(DATE(rep_date)) AS max_date
    FROM `wildfire-507219.wildfire_raw.fwi_observations`
),

recent_fwi AS (
    SELECT
        o.wmo, o.rep_date, s.lat, s.lon, s.prov, TRIM(s.name) AS name,
        o.temp, o.td, o.rh, o.ws, o.wg, o.wdir, o.pres, o.precip,
        o.rndays, o.sog, o.ffmc, o.dmc, o.dc, o.bui, o.isi, o.fwi, o.dsr
    FROM `wildfire-507219.wildfire_raw.fwi_observations` o
    INNER JOIN `wildfire-507219.wildfire_raw.stations` s ON o.wmo = s.wmo
    CROSS JOIN latest_date ld
    WHERE DATE(o.rep_date) BETWEEN DATE_SUB(ld.max_date, INTERVAL 8 DAY) AND ld.max_date
        AND s.lat IS NOT NULL
        AND s.lon IS NOT NULL
),

fwi_lagged AS (
    SELECT *,
        -- 1 day lag
        LAG(temp, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag1,
        LAG(rh, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag1,
        LAG(ws, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag1,
        LAG(precip, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag1,
        LAG(ffmc, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag1,
        LAG(dmc, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag1,
        LAG(dc, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag1,
        LAG(bui, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag1,
        LAG(isi, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag1,
        LAG(fwi, 1) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag1,
        -- 2 day lag
        LAG(temp, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag2,
        LAG(rh, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag2,
        LAG(ws, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag2,
        LAG(precip, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag2,
        LAG(ffmc, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag2,
        LAG(dmc, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag2,
        LAG(dc, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag2,
        LAG(bui, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag2,
        LAG(isi, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag2,
        LAG(fwi, 2) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag2,
        -- 3 day lag
        LAG(temp, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag3,
        LAG(rh, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag3,
        LAG(ws, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag3,
        LAG(precip, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag3,
        LAG(ffmc, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag3,
        LAG(dmc, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag3,
        LAG(dc, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag3,
        LAG(bui, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag3,
        LAG(isi, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag3,
        LAG(fwi, 3) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag3,
        -- 4 day lag
        LAG(temp, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag4,
        LAG(rh, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag4,
        LAG(ws, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag4,
        LAG(precip, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag4,
        LAG(ffmc, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag4,
        LAG(dmc, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag4,
        LAG(dc, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag4,
        LAG(bui, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag4,
        LAG(isi, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag4,
        LAG(fwi, 4) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag4,
        -- 5 day lag
        LAG(temp, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag5,
        LAG(rh, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag5,
        LAG(ws, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag5,
        LAG(precip, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag5,
        LAG(ffmc, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag5,
        LAG(dmc, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag5,
        LAG(dc, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag5,
        LAG(bui, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag5,
        LAG(isi, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag5,
        LAG(fwi, 5) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag5,
        -- 6 day lag
        LAG(temp, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag6,
        LAG(rh, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag6,
        LAG(ws, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag6,
        LAG(precip, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag6,
        LAG(ffmc, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag6,
        LAG(dmc, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag6,
        LAG(dc, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag6,
        LAG(bui, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag6,
        LAG(isi, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag6,
        LAG(fwi, 6) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag6,
        -- 7 day lag
        LAG(temp, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS temp_lag7,
        LAG(rh, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS rh_lag7,
        LAG(ws, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS ws_lag7,
        LAG(precip, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS precip_lag7,
        LAG(ffmc, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS ffmc_lag7,
        LAG(dmc, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS dmc_lag7,
        LAG(dc, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS dc_lag7,
        LAG(bui, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS bui_lag7,
        LAG(isi, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS isi_lag7,
        LAG(fwi, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_lag7,
        -- Rolling means and trend
        AVG(fwi) OVER (PARTITION BY wmo ORDER BY rep_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS fwi_rolling_7d,
        AVG(fwi) OVER (PARTITION BY wmo ORDER BY rep_date ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS fwi_rolling_3d,
        AVG(precip) OVER (PARTITION BY wmo ORDER BY rep_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS precip_rolling_7d,
        fwi - LAG(fwi, 7) OVER (PARTITION BY wmo ORDER BY rep_date) AS fwi_trend_7d
    FROM recent_fwi
),

latest_day AS (
    SELECT f.*,
        IF(f.precip > 0, 1, 0) AS rained_today,
        SAFE_DIVIDE(f.precip, NULLIF(f.rndays, 0)) AS rain_index,
        EXTRACT(MONTH FROM f.rep_date) AS month,
        EXTRACT(DAYOFYEAR FROM f.rep_date) AS day_of_year,
        IF(EXTRACT(MONTH FROM f.rep_date) BETWEEN 5 AND 10, 1, 0) AS is_fire_season
    FROM fwi_lagged f
    CROSS JOIN latest_date ld
    WHERE DATE(f.rep_date) = ld.max_date
        AND f.fwi IS NOT NULL
),

pred_1day AS (
    SELECT wmo, p.prob AS prob_1day
    FROM ML.PREDICT(
        MODEL `wildfire-507219.wildfire_features.model_fire_1day`,
        (SELECT * EXCEPT (rep_date, lat, lon, name) FROM latest_day)
    ),
    UNNEST(predicted_large_fire_in_1_day_probs) AS p
    WHERE p.label = 1
),

pred_3day AS (
    SELECT wmo, p.prob AS prob_3day
    FROM ML.PREDICT(
        MODEL `wildfire-507219.wildfire_features.model_fire_3day`,
        (SELECT * EXCEPT (rep_date, lat, lon, name) FROM latest_day)
    ),
    UNNEST(predicted_large_fire_in_3_days_probs) AS p
    WHERE p.label = 1
),

pred_7day AS (
    SELECT wmo, p.prob AS prob_7day
    FROM ML.PREDICT(
        MODEL `wildfire-507219.wildfire_features.model_fire_7day`,
        (SELECT * EXCEPT (rep_date, lat, lon, name) FROM latest_day)
    ),
    UNNEST(predicted_large_fire_in_7_days_probs) AS p
    WHERE p.label = 1
)

SELECT
    d.wmo,
    TRIM(d.name) AS name,
    TRIM(d.prov) AS prov,
    d.lat,
    d.lon,
    DATE(d.rep_date) AS prediction_date,
    d.fwi,
    d.temp,
    d.rh,
    d.ws,
    d.precip,
    ROUND(p1.prob_1day, 4) AS prob_fire_1day,
    ROUND(p3.prob_3day, 4) AS prob_fire_3day,
    ROUND(p7.prob_7day, 4) AS prob_fire_7day,
    CASE
        WHEN p3.prob_3day >= 0.5  THEN 'EXTREME'
        WHEN p3.prob_3day >= 0.3  THEN 'HIGH'
        WHEN p3.prob_3day >= 0.15 THEN 'MODERATE'
        WHEN p3.prob_3day >= 0.05 THEN 'LOW'
        ELSE 'VERY LOW'
    END AS risk_tier
FROM latest_day d
LEFT JOIN pred_1day p1 ON d.wmo = p1.wmo
LEFT JOIN pred_3day p3 ON d.wmo = p3.wmo
LEFT JOIN pred_7day p7 ON d.wmo = p7.wmo
ORDER BY prob_fire_3day DESC
