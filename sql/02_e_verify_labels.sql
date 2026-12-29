-- Part of the exact-day label step (see README). Run the 02_* files in order.
-- Bounding-box pre-filter keeps CPU under the on-demand limit.

-- Verify
SELECT
    SUM(large_fire_in_1_day)  AS fires_day1,
    SUM(large_fire_in_3_days) AS fires_day3,
    SUM(large_fire_in_7_days) AS fires_day7,
    COUNT(*) AS total_rows
FROM `wildfire-507219.wildfire_features.ml_dataset`;
