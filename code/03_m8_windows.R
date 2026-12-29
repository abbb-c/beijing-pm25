# 从仓库根目录运行 Rscript code/03_m8_windows.R（仅需基础 R）。
# 复现报告 4.1.3 的窗口对照，并列出表 6a、6b 的五交互项基准及加权结果。
# 只写两张汇总表，不改动正式模型、预测文件或 2014 年留出测试。
source("code/00_config.R", encoding = "UTF-8")
source("code/03_regression.R", encoding = "UTF-8")
source("code/03_intraday_features.R", encoding = "UTF-8")

# 固定表 6 中的 x1 至 x7，替换窗口时由模型公式同步更新乘积项。
window_candidates <- function(dates) {
  base <- read_intraday_features(RAW_FILE, dates, MIN_HOURS)
  base <- base[c("pm_decay30", "NW3", "SE3", "p_late", "pdiff2_4", "tdiff2_4", "pmdiff3_6")]
  names(base) <- paste0("x", 1:7)

  # 与 read_intraday_features 一致，只在特征日内插值，首尾沿用最近观测。
  days <- seq(as.Date("2010-01-01"), max(dates), by = "day")
  raw <- read.csv(RAW_FILE, nrows = 24L * length(days), check.names = FALSE)
  pos <- match(dates, days)
  hourly <- function(x) matrix(x, ncol = 24L, byrow = TRUE)[pos, , drop = FALSE]
  pm <- hourly(raw[["pm2.5"]])
  for (i in which(rowSums(is.na(pm)) > 0L)) {
    pm[i, ] <- approx(0:23, pm[i, ], xout = 0:23, rule = 2)$y
  }
  decay <- function(rate) {
    w <- rate^(23:0)
    drop(pm %*% (w / sum(w)))
  }
  stopifnot(isTRUE(all.equal(decay(0.30), base$x1)))
  # 将钟点转为从 1 开始的列号。联合调整保持东南风占比和晚间平均气压不变。
  at <- function(x, hour) x[, hour + 1L]
  nw2 <- rowMeans(hourly(raw$cbwd == "NW")[, (22:23) + 1L])
  pressure <- hourly(raw$PRES)
  temp <- hourly(raw$TEMP)
  list(
    decay15 = transform(base, x1 = decay(0.15)),
    original = base,
    decay40 = transform(base, x1 = decay(0.40)),
    hour23 = transform(base, x1 = at(pm, 23)),
    mean21_23 = transform(base, x1 = rowMeans(pm[, (21:23) + 1L])),
    nw2_only = transform(base, x2 = nw2),
    joint = transform(base, x2 = nw2, x5 = at(pressure, 23) - at(pressure, 18),
                      x6 = at(temp, 23) - at(temp, 15), x7 = at(pm, 23) - at(pm, 15))
  )
}

run_window_comparison <- function() {
  d <- read_regression_data(file.path(DIR_PROCESSED, "daily_model.csv"),
                            FEAT_BASE, SPLIT_TRAIN, SPLIT_VALID)
  candidates <- window_candidates(d$feature_date)
  y <- d$pm25_next
  train <- which(d$split == "train")
  valid <- which(d$split == "validation")
  high <- y > 200  # 回归误差分析中的实测日均浓度，单位为 μg/m³
  four <- pm25_next ~ x1 + x2 + x3 + x4 + x5 + x6 + x7 +
    x1:x2 + x1:x3 + x1:x5 + x1:x7
  five <- update(four, . ~ . - x1:x3 + x2:x6 + x4:x5)
  rmse <- function(errors) sqrt(mean(errors^2))

  # 每折重新估计中心和回归系数。权重只用于拟合，所有 RMSE 均按日等权。
  errors <- function(x, formula, past, future, weight = 1) {
    stopifnot(max(d$target_date[past]) < min(d$target_date[future]))
    centers <- colMeans(x[past, ])
    fit_data <- center_intraday(x[past, ], centers)
    fit_data$pm25_next <- y[past]
    fit_data$w <- ifelse(high[past], weight, 1)
    fit <- lm(formula, data = fit_data, weights = w, na.action = na.fail)
    stopifnot(fit$rank == length(coef(fit)))
    model <- list(fit = fit, centers = centers)
    predict_concentration(model, x[future, ]) - y[future]
  }

  # 按目标日划分。初始用 2010 年，逐季扩大训练集至上季末，整季预测一次。
  dates <- d$target_date[train]
  initial <- as.integer(format(dates, "%Y")) == min(SPLIT_TRAIN)
  quarter_id <- paste0(format(dates, "%Y"), quarters(dates))
  folds <- split(train[!initial], quarter_id[!initial])
  held_out <- unlist(folds, use.names = FALSE)
  stopifnot(identical(held_out, train[!initial]), length(folds) == 8L,
            sum(initial) == 318L, length(held_out) == 639L, length(valid) == 357L)
  histories <- lapply(folds, function(future) train[dates < d$target_date[future[1L]]])
  fold_details <- data.frame(quarter = names(folds), train_n = lengths(histories),
                             forecast_n = lengths(folds))
  results <- list()
  for (id in c(names(candidates), "five_ols", "five_weighted")) {
    screening <- id %in% names(candidates)
    x <- if (screening) candidates[[id]] else candidates$original
    formula <- if (screening) four else five
    weight <- if (id == "five_weighted") 1.5 else 1
    blocks <- Map(function(past, future) {
      errors(x, formula, past, future, weight)
    }, histories, folds)
    fold_details[[id]] <- vapply(blocks, rmse, numeric(1))
    pooled <- unlist(blocks, use.names = FALSE)
    # 仅为原窗口、联合调整及表 6a/6b 的对照报告 2013 年结果。
    compare <- id %in% c("original", "joint", "five_ols", "five_weighted")
    e <- if (compare) errors(x, formula, train, valid, weight) else numeric()
    labels <- attr(terms(formula), "term.labels")
    results[[id]] <- data.frame(
      scenario = id, interactions = paste(labels[grepl(":", labels)], collapse = "+"),
      weight_above_200 = weight, rolling_n = length(pooled), rolling_RMSE = rmse(pooled),
      validation_n = length(e), validation_RMSE = if (compare) rmse(e) else NA_real_,
      high_n = if (compare) sum(high[valid]) else NA_integer_,
      high_RMSE = if (compare) rmse(e[high[valid]]) else NA_real_
    )
  }
  dir.create(DIR_TABLES, recursive = TRUE, showWarnings = FALSE)
  # 二进制连接使 Windows 和 Linux 下的 CSV 都使用 LF 换行。
  write_result <- function(data, filename) {
    out <- file(file.path(DIR_TABLES, filename), open = "wb")
    on.exit(close(out))
    write.csv(data, out, row.names = FALSE, na = "")
  }
  write_result(do.call(rbind, results), "reg_m8_windows.csv")
  write_result(fold_details, "reg_m8_window_folds.csv")
}

if (sys.nframe() == 0L) run_window_comparison()
