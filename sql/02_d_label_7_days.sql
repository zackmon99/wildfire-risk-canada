-- Part of the exact-day label step (see README). Run the 02_* files in order.
-- Bounding-box pre-filter keeps CPU under the on-demand limit.

-- Step: 7-day label
UPDATE `wildfire-507219.wildfire_features.ml_dataset` m
SET large_fire_in_7_days = (
    SELECT IFNULL(MAX(1), 0)
    FROM `wildfire-507219.wildfire_raw.fire_points` f
    WHERE f.SIZE_HA >= 200
    AND f.YEAR BETWEEN 2000 AND 2024
    AND DATE(f.REP_DATE) = DATE_ADD(DATE(m.rep_date), INTERVAL 7 DAY)
    AND ABS(f.LATITUDE  - m.lat) < 1.5
    AND ABS(f.LONGITUDE - m.lon) < 2.5
    AND ST_DWITHIN(
        ST_GEOGPOINT(m.lon, m.lat),
        ST_GEOGPOINT(f.LONGITUDE, f.LATITUDE),
        150000)
)
WHERE TRUE;
