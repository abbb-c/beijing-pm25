# 03_regression.R
# 负责人：B
# 职责：用训练集拟合回归模型，在训练集和验证集计算指标。
# 运行：从仓库根目录执行 Rscript code/03_regression.R。
# 输入：共享日表（日期、标签和 M1–M7 特征），原始小时表（M8 特征）
# 输出：outputs/models/reg_*.rds
#       outputs/predictions/reg_*.csv   列：model, split, target_date, y_true, y_pred
#       outputs/predictions/reg_replay.csv  Shiny 回放接口（含 M1–M8）
#       docs/examples/reg_replay_example.csv  验证集选定模型接口样例
#       outputs/tables/reg_compare.csv  MAE / RMSE / R²
#       outputs/figures/reg_resid_*.png 残差与拟合值、ACF
#
# 基线与气象候选模型：
#   M1  朴素基线：y_pred = pm25_today
#   M2  log(y) ~ pm25_today + 月份哑变量
#   M3  log(y) ~ pm25_today + 月份哑变量 + TEMP + DEWP + PRES + Iws
#   M4  M3 + NW/NE/SE 风向占比（cv 为参照）
#   M5  M4 + rain_acc_hours_max
#   M6  M4 + snow_acc_hours_max
#   M7  M4 + rain_acc_hours_max + snow_acc_hours_max
#   M8  原浓度尺度 OLS，使用特征日内 PM2.5、风向、气压和气温
#
# 诊断必须包含：VIF、残差 vs 拟合值、残差 ACF、Cook 距离、系数 95% 区间
# 依赖：00_config.R、data/processed/daily_model.csv

read_regression_data <- function(path, features, train_years, validation_year) {
  data <- read.csv(path, stringsAsFactors = FALSE)
  required <- c("feature_date", "target_date", "split", "pm25_next", features)
  missing <- setdiff(required, names(data))
  if (length(missing)) {
    stop("Missing columns in the daily table: ", paste(missing, collapse = ", "))
  }

  data <- data[data$split %in% c("train", "validation"), required, drop = FALSE]
  data$feature_date <- as.Date(data$feature_date, format = "%Y-%m-%d")
  data$target_date <- as.Date(data$target_date, format = "%Y-%m-%d")
  if (anyNA(data) || anyDuplicated(data$target_date) ||
      any(data$target_date - data$feature_date != 1L)) {
    stop("Train/validation rows must be complete and have unique consecutive date pairs.")
  }

  target_year <- as.integer(format(data$target_date, "%Y"))
  expected_split <- ifelse(target_year %in% train_years, "train",
                           ifelse(target_year == validation_year, "validation", NA))
  if (anyNA(expected_split) || !identical(data$split, expected_split) ||
      !all(c("train", "validation") %in% data$split)) {
    stop("Both splits must be present and match the configured target-date years.")
  }

  numeric_columns <- data[c("pm25_next", features)]
  finite_numeric <- vapply(numeric_columns, function(x) {
    is.numeric(x) && all(is.finite(x))
  }, logical(1))
  if (!all(finite_numeric) || any(data$pm25_next <= 0) || any(data$pm25_today < 0)) {
    stop("Regression inputs must be finite, with a strictly positive log response.")
  }
  if (any(data$month != as.integer(format(data$feature_date, "%m")))) {
    stop("Month must match feature_date.")
  }

  data$month <- factor(data$month, levels = 1:12)
  data[order(data$target_date), ]
}

fit_log_model <- function(model, features, train) {
  formula <- reformulate(features, response = "log(pm25_next)", env = baseenv())
  fit <- lm(formula,
            data = train, na.action = na.fail)
  if (fit$rank != length(coef(fit)) || df.residual(fit) <= 0L) {
    stop(model, " has a rank-deficient design or no residual degrees of freedom.")
  }
  list(model = model, fit = fit, smearing_factor = mean(exp(residuals(fit))))
}

predict_concentration <- function(model, data) {
  if (is.null(model$fit)) {
    return(data[[model$predictor]])
  }
  if (!is.null(model$centers)) {
    centered <- center_intraday(data, model$centers)
    return(pmax(0, predict(model$fit, newdata = centered, na.action = na.fail)))
  }
  # Duan smearing corrects retransformation to the original concentration scale.
  # The factor is estimated once from training residuals and reused in validation.
  exp(predict(model$fit, newdata = data, na.action = na.fail)) * model$smearing_factor
}

regression_metrics <- function(predictions) {
  errors <- predictions$y_pred - predictions$y_true
  sst <- sum((predictions$y_true - mean(predictions$y_true))^2)
  data.frame(model = predictions$model[1L], split = predictions$split[1L],
             n = nrow(predictions), MAE = mean(abs(errors)),
             RMSE = sqrt(mean(errors^2)),
             R2 = if (sst > 0) 1 - sum(errors^2) / sst else NA_real_)
}

coefficient_intervals <- function(model) {
  fit <- model$fit
  estimates <- coef(summary(fit))
  ci <- confint(fit, level = 0.95)
  data.frame(model = model$model, term = rownames(estimates),
             estimate = estimates[, "Estimate"], std_error = estimates[, "Std. Error"],
             conf_low_95 = ci[, 1L], conf_high_95 = ci[, 2L])
}

variance_inflation <- function(model) {
  fit <- model$fit
  # Use the coefficient correlation matrix, omitting the intercept.
  # Report month as a whole term, with its degrees of freedom.
  corr <- cov2cor(vcov(fit)[-1L, -1L, drop = FALSE])
  assignment <- attr(model.matrix(fit), "assign")[-1L]
  labels <- attr(terms(fit), "term.labels")
  logdet <- function(x) as.numeric(determinant(x, logarithm = TRUE)$modulus)
  logdet_all <- logdet(corr)
  do.call(rbind, lapply(seq_along(labels), function(i) {
    in_term <- assignment == i
    df <- sum(in_term)
    gvif <- exp(logdet(corr[in_term, in_term, drop = FALSE]) +
                  logdet(corr[!in_term, !in_term, drop = FALSE]) - logdet_all)
    data.frame(model = model$model, term = labels[i], df = df,
               VIF = if (df == 1L) gvif else NA_real_,
               GVIF = gvif, GVIF_adjusted = gvif^(1 / (2 * df)))
  }))
}

calendar_acf <- function(model, residuals_by_date, max_lag = 30L) {
  dates <- residuals_by_date$target_date
  errors <- residuals_by_date$residual
  do.call(rbind, lapply(seq_len(max_lag), function(lag) {
    later <- match(dates + lag, dates)
    paired <- !is.na(later)
    # Only residuals exactly lag calendar days apart contribute.
    r <- if (sum(paired) > 1L) cor(errors[paired], errors[later[paired]]) else NA_real_
    data.frame(model = model, lag_days = lag, n_pairs = sum(paired), acf = r)
  }))
}

plot_regression_diagnostics <- function(directory, diagnostics, acf) {
  draw_png <- function(name, title, draw_panel) {
    panel_count <- length(diagnostics)
    png(file.path(directory, name), width = 800 * panel_count, height = 700, res = 140)
    on.exit(dev.off(), add = TRUE)
    par(mfrow = c(1, panel_count), mar = c(4.5, 4.4, 2.8, 1.2), oma = c(0, 0, 2.6, 0),
        las = 1, mgp = c(2.8, 0.75, 0), bty = "l", family = "sans")
    for (model in names(diagnostics)) {
      draw_panel(diagnostics[[model]], model)
    }
    mtext(title, side = 3, outer = TRUE, line = 0.8, font = 2, cex = 1.15)
  }

  ink <- "#135D78"
  reference <- "#A84B35"
  draw_png("reg_resid_fitted.png", "Training residuals vs. fitted values", function(d, model) {
    scale <- if (d$response_scale[1L] == "log") "log concentration" else "ug/m3"
    plot(d$fitted_value, d$residual, type = "n", main = model,
         xlab = paste0("Fitted value (", scale, ")"),
         ylab = paste0("Residual (", scale, ")"))
    grid(col = "#E3E9ED")
    abline(h = 0, lty = 2, col = "#6A7479")
    points(d$fitted_value, d$residual, pch = 16, cex = 0.52,
           col = adjustcolor(ink, alpha.f = 0.37))
    lines(lowess(d$fitted_value, d$residual), col = reference, lwd = 2)
  })

  acf_range <- range(c(0, acf$acf), na.rm = TRUE)
  draw_png("reg_resid_acf.png", "Training residual autocorrelation by calendar day",
           function(d, model) {
    a <- acf[acf$model == model, ]
    plot(a$lag_days, a$acf, type = "n", main = model, ylim = extendrange(acf_range, f = 0.08),
         xlab = "Lag (days)", ylab = "Residual correlation")
    grid(col = "#E3E9ED")
    abline(h = 0, col = "#6A7479")
    segments(a$lag_days, 0, a$lag_days, a$acf, col = ink, lwd = 2)
  })

  max_cook <- max(vapply(diagnostics, function(x) max(x$cooks_distance), numeric(1)))
  draw_png("reg_resid_cook.png", "Training influence by target date", function(d, model) {
    cutoff <- 4 / nrow(d)
    plot(d$target_date, d$cooks_distance, type = "n", main = model,
         ylim = c(0, 1.12 * max(max_cook, cutoff)),
         xlab = "Target date", ylab = "Cook's distance")
    grid(col = "#E3E9ED")
    abline(h = cutoff, col = reference, lty = 2)
    segments(d$target_date, 0, d$target_date, d$cooks_distance, col = ink)
    top <- which.max(d$cooks_distance)
    points(d$target_date[top], d$cooks_distance[top], col = reference, pch = 16)
    text(d$target_date[top], d$cooks_distance[top], format(d$target_date[top]),
         pos = 3, cex = 0.8, offset = 0.5, xpd = NA)
    legend("topright", "4 / n reference", lty = 2, col = reference, bty = "n", cex = 0.8)
  })
}

run_regression <- function() {
  sys.source("code/00_config.R", envir = environment())
  source("code/03_intraday_features.R")
  original_features <- c(FEAT_BASE, FEAT_WX)
  # The four shares sum to one. Leave cv (calm or variable wind) as reference.
  wind_features <- c(original_features, setdiff(FEAT_WIND, "wind_cv_share"))
  data <- read_regression_data(file.path(DIR_PROCESSED, "daily_model.csv"),
                               c(original_features, FEAT_WIND, FEAT_RAIN, FEAT_SNOW),
                               SPLIT_TRAIN, SPLIT_VALID)
  shares <- as.matrix(data[FEAT_WIND])
  if (any(shares < 0 | shares > 1) ||
      any(abs(rowSums(shares) - 1) > 1e-9) ||
      any(as.matrix(data[c(FEAT_RAIN, FEAT_SNOW)]) < 0)) {
    stop("Invalid feature-day wind shares or precipitation counters.")
  }
  intraday <- read_intraday_features(RAW_FILE, data$feature_date, MIN_HOURS)
  data <- cbind(data, intraday)
  splits <- list(train = data[data$split == "train", ],
                 validation = data[data$split == "validation", ])
  train <- splits$train
  models <- list(
    M1 = list(model = "M1", predictor = "pm25_today"),
    M2 = fit_log_model("M2", FEAT_BASE, train),
    M3 = fit_log_model("M3", original_features, train),
    M4 = fit_log_model("M4", wind_features, train),
    M5 = fit_log_model("M5", c(wind_features, FEAT_RAIN), train),
    M6 = fit_log_model("M6", c(wind_features, FEAT_SNOW), train),
    M7 = fit_log_model("M7", c(wind_features, FEAT_RAIN, FEAT_SNOW), train),
    M8 = fit_intraday_model(train, names(intraday))
  )

  predictions <- lapply(models, function(model) {
    lapply(splits, function(rows) {
      y_pred <- predict_concentration(model, rows)
      if (any(!is.finite(y_pred))) {
        stop(model$model, " generated non-finite concentrations.")
      }
      data.frame(model = model$model, split = rows$split, target_date = rows$target_date,
                 y_true = rows$pm25_next, y_pred = unname(y_pred))
    })
  })
  comparison <- do.call(rbind, lapply(predictions, function(by_split) {
    do.call(rbind, lapply(by_split, regression_metrics))
  }))
  replay_fields <- c("target_date", "split", "model", "y_pred")
  replay <- do.call(rbind, lapply(predictions, function(by_split) {
    do.call(rbind, by_split)[replay_fields]
  }))
  validation_scores <- comparison[comparison$split == "validation", ]
  selected_model <- validation_scores$model[which.min(validation_scores$RMSE)]
  replay_example <- head(predictions[[selected_model]]$validation[replay_fields], 3L)

  fitted_models <- models[setdiff(names(models), "M1")]
  coefficients <- do.call(rbind, lapply(fitted_models, coefficient_intervals))
  vif <- do.call(rbind, lapply(fitted_models, variance_inflation))
  diagnostics <- lapply(fitted_models, function(model) {
    data.frame(model = model$model, split = "train", target_date = train$target_date,
               response_scale = if (is.null(model$centers)) "log" else "concentration",
               fitted_value = fitted(model$fit), residual = residuals(model$fit),
               cooks_distance = cooks.distance(model$fit))
  })
  acf <- do.call(rbind, lapply(diagnostics, function(d) calendar_acf(d$model[1L], d)))

  for (dir in c(DIR_MODELS, DIR_PREDICTIONS, DIR_TABLES, DIR_FIGURES)) {
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  }
  dir.create("docs/examples", recursive = TRUE, showWarnings = FALSE)
  write.csv(replay, file.path(DIR_PREDICTIONS, "reg_replay.csv"), row.names = FALSE)
  write.csv(replay_example, "docs/examples/reg_replay_example.csv", row.names = FALSE)
  for (id in names(models)) {
    file_stem <- paste0("reg_", tolower(id))
    saveRDS(models[[id]], file.path(DIR_MODELS, paste0(file_stem, ".rds")))
    write.csv(do.call(rbind, predictions[[id]]),
              file.path(DIR_PREDICTIONS, paste0(file_stem, ".csv")), row.names = FALSE)
  }
  tables <- list(reg_compare = comparison, reg_coefficients = coefficients, reg_vif = vif,
                 reg_resid_diagnostics = do.call(rbind, diagnostics), reg_resid_acf = acf)
  for (table in names(tables)) {
    write.csv(tables[[table]], file.path(DIR_TABLES, paste0(table, ".csv")), row.names = FALSE)
  }
  diagnostic_models <- setdiff(unique(c("M2", "M3", "M7", selected_model)), "M1")
  plot_regression_diagnostics(DIR_FIGURES, diagnostics[diagnostic_models], acf)
  print(comparison, row.names = FALSE)
  message("Selected model by validation RMSE: ", selected_model)
  invisible(comparison)
}

if (sys.nframe() == 0L) run_regression()
