-- Part of the exact-day label step (see README). Run the 02_* files in order.
-- Bounding-box pre-filter keeps CPU under the on-demand limit.

ALTER TABLE `wildfire-507219.wildfire_features.ml_dataset`
ADD COLUMN large_fire_in_1_day INT64,
ADD COLUMN large_fire_in_3_days INT64,
ADD COLUMN large_fire_in_7_days INT64;
