# Run explicitly after model-freeze-v1. Use the saved training fit.
source("code/00_config.R")
source("code/03_regression.R")
source("code/03_intraday_features.R")

daily <- read.csv(file.path(DIR_PROCESSED, "daily_model.csv"))
rows <- daily[daily$split == "test", ]
rows$target_date <- as.Date(rows$target_date)
rows$feature_date <- as.Date(rows$feature_date)
stopifnot(nrow(rows) == 350L, !anyDuplicated(rows$target_date),
          all(format(rows$target_date, "%Y") == SPLIT_TEST),
          all(rows$target_date - rows$feature_date == 1L),
          all(is.finite(rows$pm25_next)))
features <- read_intraday_features(RAW_FILE, rows$feature_date, MIN_HOURS)
model <- readRDS(file.path(DIR_MODELS, "reg_m8.rds"))
pred <- predict_concentration(model, cbind(rows, features))
stopifnot(model$model == "M8", all(is.finite(pred)))
results <- data.frame(model = "M8", split = rows$split, target_date = rows$target_date,
                      y_true = rows$pm25_next, y_pred = unname(pred))
baseline <- transform(results, model = "M1", y_pred = rows$pm25_today)
scores <- rbind(regression_metrics(baseline), regression_metrics(results))
write.csv(baseline, file.path(DIR_PREDICTIONS, "reg_m1_test.csv"), row.names = FALSE)
write.csv(results, file.path(DIR_PREDICTIONS, "reg_m8_test.csv"), row.names = FALSE)
write.csv(scores, file.path(DIR_TABLES, "reg_test.csv"), row.names = FALSE)
print(scores)
