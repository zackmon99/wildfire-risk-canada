-- 01_ml_dataset.sql
-- Station-day feature table, 2000-2024. One row per station per day with:
--   current FWI features, lags for days 1-7, rolling means, engineered rain/season features,
--   and the ORIGINAL "within N days" labels (large fire >= 200 ha within 150 km).
-- The "within" labels are NOT used by the models; sql/02_exact_day_labels.sql adds the
-- "exactly in N days" labels that the models train on. This query is the slow one
-- (CROSS JOIN with large fires); expect several minutes.
-- Prerequisite: dataset wildfire_features exists (bq mk --location=northamerica-northeast1 wildfire_features).

CREATE OR REPLACE TABLE `wildfire-507219.wildfire_features.ml_dataset` AS

WITH

fwi_with_coords AS (
    SELECT
        o.wmo, o.rep_date, s.lat, s.lon, s.prov, s.name,
        o.temp, o.td, o.rh, o.ws, o.wg, o.wdir, o.pres, o.precip, o.rndays, o.sog,
        o.ffmc, o.dmc, o.dc, o.bui, o.isi, o.fwi, o.dsr
    FROM `wildfire-507219.wildfire_raw.fwi_observations` o
    INNER JOIN `wildfire-507219.wildfire_raw.stations` s
        ON o.wmo = s.wmo
    WHERE DATE(o.rep_date) BETWEEN '2000-01-01' AND '2024-12-31'
        AND s.lat IS NOT NULL
        AND s.lon IS NOT NULL
        AND o.fwi IS NOT NULL
),

fwi_lagged AS (
    SELECT
        *,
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
    FROM fwi_with_coords
),

large_fires AS (
    SELECT NFDBFIREID, LATITUDE, LONGITUDE, DATE(REP_DATE) AS fire_date, SIZE_HA
    FROM `wildfire-507219.wildfire_raw.fire_points`
    WHERE SIZE_HA >= 200
        AND YEAR BETWEEN 2000 AND 2024
        AND LATITUDE IS NOT NULL
        AND LONGITUDE IS NOT NULL
),

labeled AS (
    SELECT
        f.wmo,
        f.rep_date,
        MAX(IF(
            ST_DWITHIN(ST_GEOGPOINT(f.lon, f.lat), ST_GEOGPOINT(lf.LONGITUDE, lf.LATITUDE), 150000)
            AND lf.fire_date BETWEEN DATE(f.rep_date) AND DATE_ADD(DATE(f.rep_date), INTERVAL 1 DAY),
            1, 0)) AS large_fire_within_1_day,
        MAX(IF(
            ST_DWITHIN(ST_GEOGPOINT(f.lon, f.lat), ST_GEOGPOINT(lf.LONGITUDE, lf.LATITUDE), 150000)
            AND lf.fire_date BETWEEN DATE(f.rep_date) AND DATE_ADD(DATE(f.rep_date), INTERVAL 3 DAY),
            1, 0)) AS large_fire_within_3_days,
        MAX(IF(
            ST_DWITHIN(ST_GEOGPOINT(f.lon, f.lat), ST_GEOGPOINT(lf.LONGITUDE, lf.LATITUDE), 150000)
            AND lf.fire_date BETWEEN DATE(f.rep_date) AND DATE_ADD(DATE(f.rep_date), INTERVAL 7 DAY),
            1, 0)) AS large_fire_within_7_days
    FROM fwi_lagged f
    CROSS JOIN large_fires lf
    GROUP BY f.wmo, f.rep_date
),

engineered AS (
    SELECT
        f.*,
        IF(f.precip > 0, 1, 0) AS rained_today,
        SAFE_DIVIDE(f.precip, NULLIF(f.rndays, 0)) AS rain_index,
        EXTRACT(MONTH FROM f.rep_date) AS month,
        EXTRACT(DAYOFYEAR FROM f.rep_date) AS day_of_year,
        IF(EXTRACT(MONTH FROM f.rep_date) BETWEEN 5 AND 10, 1, 0) AS is_fire_season
    FROM fwi_lagged f
)

SELECT
    e.*,
    l.large_fire_within_1_day,
    l.large_fire_within_3_days,
    l.large_fire_within_7_days
FROM engineered e
INNER JOIN labeled l
    ON e.wmo = l.wmo
    AND e.rep_date = l.rep_date;
