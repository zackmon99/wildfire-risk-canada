-- 05_evaluate_models.sql
-- Test-set (2023-2024) metrics. Results from the last training run:
--   1-day: ROC-AUC 0.906 | 3-day: 0.896 | 7-day: 0.887
--   recall ~0.88-0.90, precision ~0.04 (auto_class_weights favours recall); base rate ~0.65%.

-- 1day
SELECT * FROM ML.EVALUATE(
    MODEL `wildfire-507219.wildfire_features.model_fire_1day`,
    (SELECT * FROM `wildfire-507219.wildfire_features.ml_test`));

-- 3day
SELECT * FROM ML.EVALUATE(
    MODEL `wildfire-507219.wildfire_features.model_fire_3day`,
    (SELECT * FROM `wildfire-507219.wildfire_features.ml_test`));

-- 7day
SELECT * FROM ML.EVALUATE(
    MODEL `wildfire-507219.wildfire_features.model_fire_7day`,
    (SELECT * FROM `wildfire-507219.wildfire_features.ml_test`));

-- Precision / recall by threshold (change the model name for 1day / 7day)
SELECT
    threshold,
    recall,
    SAFE_DIVIDE(true_positives, true_positives + false_positives) AS precision,
    false_positive_rate
FROM ML.ROC_CURVE(
    MODEL `wildfire-507219.wildfire_features.model_fire_3day`,
    (SELECT * FROM `wildfire-507219.wildfire_features.ml_test`)
)
ORDER BY threshold;
