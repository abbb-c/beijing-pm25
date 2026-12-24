# 05_evaluate.R
# 负责人：D
# Rscript code/05_evaluate.R                  只复算验证集，生成 final_metrics.csv
# Rscript code/05_evaluate.R --split=test     冻结后复算已生成的测试预测，另存 final_metrics_test.csv
# 只读共享日表、逐模型预测、分类标签定义和已选概率阈值。此脚本不拟合模型或挑选阈值。

read_evaluation_csv <- function(path, required) {
  if (!file.exists(path)) stop("找不到评估输入：", path)
  data <- read.csv(path, stringsAsFactors = FALSE)
  missing <- setdiff(required, names(data))
  if (length(missing)) {
    stop(path, " 缺少字段：", paste(missing, collapse = ", "))
  }
  data
}

read_prediction_split <- function(directory, prefix, value, split) {
  suffix <- if (split == "test") "(_test)?" else ""
  pattern <- paste0("^", prefix, "[0-9]+", suffix, "\\.csv$")
  files <- list.files(directory, pattern = pattern, full.names = TRUE)
  fields <- c("model", "split", "target_date", "y_true", value)
  predictions <- lapply(files, function(path) {
    data <- read_evaluation_csv(path, fields)
    data[data$split %in% split, fields, drop = FALSE]
  })
  rows <- do.call(rbind, predictions)
  if (is.null(rows) || !nrow(rows)) {
    stop("没有 ", split, " 集的逐模型预测：", prefix,
         "。请先生成该数据段的预测文件。")
  }
  if (anyNA(rows$model) || any(!nzchar(rows$model))) stop("预测记录缺少模型名。")
  base::split(rows, rows$model)
}

align_prediction <- function(rows, truth, model, outcome, value) {
  if (anyNA(rows$target_date) || anyDuplicated(rows$target_date) ||
      !setequal(rows$target_date, truth$target_date)) {
    stop(model, " 的预测日期有重复、遗漏或不属于所选数据段。")
  }
  rows <- rows[match(truth$target_date, rows$target_date), ]
  if (!is.numeric(rows$y_true) ||
      !isTRUE(all.equal(rows$y_true, truth[[outcome]], tolerance = 1e-10))) {
    stop(model, " 的实测值或标签与共享日表不一致。")
  }
  prediction <- rows[[value]]
  if (!is.numeric(prediction) || any(!is.finite(prediction))) {
    stop(model, " 含无效预测。")
  }
  prediction
}

ratio_or_na <- function(numerator, denominator) {
  if (denominator == 0) NA_real_ else numerator / denominator
}

regression_scores <- function(y, prediction) {
  error <- prediction - y
  sse <- sum(error^2)
  sst <- sum((y - mean(y))^2)
  list(MAE = mean(abs(error)), RMSE = sqrt(mean(error^2)),
       R2 = 1 - ratio_or_na(sse, sst))
}

classification_scores <- function(y, probability, threshold) {
  alarm <- probability >= threshold
  tp <- sum(alarm & y == 1)
  fp <- sum(alarm & y == 0)
  fn <- sum(!alarm & y == 1)
  tn <- sum(!alarm & y == 0)
  positives <- tp + fn
  negatives <- fp + tn

  # ROC-AUC uses average ranks. PR-AUC uses average precision, grouping tied scores.
  ranks <- rank(probability, ties.method = "average")
  auc <- ratio_or_na(sum(ranks[y == 1]) - positives * (positives + 1) / 2,
                     positives * negatives)
  pr_auc <- NA_real_
  if (positives > 0) {
    order_by_score <- order(probability, decreasing = TRUE)
    last_tied <- which(!duplicated(probability[order_by_score], fromLast = TRUE))
    tp_at_cutoff <- cumsum(y[order_by_score] == 1)[last_tied]
    recall <- tp_at_cutoff / positives
    pr_auc <- sum(diff(c(0, recall)) * tp_at_cutoff / last_tied)
  }
  list(AUC = auc, PR_AUC = pr_auc, Brier = mean((probability - y)^2),
       threshold = threshold, precision = ratio_or_na(tp, tp + fp),
       recall = ratio_or_na(tp, positives), F1 = ratio_or_na(2 * tp, 2 * tp + fp + fn),
       TP = tp, FP = fp, FN = fn, TN = tn)
}

evaluate_project <- function(split = "validation") {
  stopifnot(split %in% c("validation", "test"))
  config <- new.env(parent = baseenv())
  sys.source("code/00_config.R", envir = config)
  truth <- read_evaluation_csv(
    file.path(config$DIR_PROCESSED, "daily_model.csv"),
    c("target_date", "split", "pm25_next", "high_pm25_next", "high150_pm25_next")
  )
  truth <- truth[truth$split %in% split, ]
  year <- if (split == "validation") config$SPLIT_VALID else config$SPLIT_TEST
  if (!nrow(truth) || anyNA(truth$target_date) || anyDuplicated(truth$target_date) ||
      !all(substr(truth$target_date, 1, 4) %in% as.character(year))) {
    stop("共享日表的 ", split, " 日期不符合配置。")
  }
  if (any(!is.finite(truth$pm25_next)) ||
      !isTRUE(all(truth$high_pm25_next == (truth$pm25_next > config$TH_MAIN))) ||
      !isTRUE(all(truth$high150_pm25_next == (truth$pm25_next > config$TH_EXTRA)))) {
    stop("共享日表的浓度或分类标签不符合阈值口径。")
  }

  reg <- read_prediction_split(config$DIR_PREDICTIONS, "reg_m", "y_pred", split)
  clf <- read_prediction_split(config$DIR_PREDICTIONS, "clf_c", "y_prob", split)
  definitions <- unique(read_evaluation_csv(
    file.path(config$DIR_TABLES, "clf_metrics.csv"), c("model", "outcome")
  )[c("model", "outcome")])
  thresholds <- read_evaluation_csv(
    file.path(config$DIR_TABLES, "clf_threshold.csv"), c("model", "selected", "threshold")
  )
  thresholds <- thresholds[thresholds$selected %in% 1L, ]

  score_columns <- c("MAE", "RMSE", "R2", "AUC", "PR_AUC", "Brier", "threshold",
                     "precision", "recall", "F1", "TP", "FP", "FN", "TN")
  row <- function(task, model, outcome, scores) {
    result <- as.list(setNames(rep(NA_real_, length(score_columns)), score_columns))
    result[names(scores)] <- scores
    data.frame(task = task, model = model, split = split, outcome = outcome,
               n = nrow(truth), result)
  }
  regression <- lapply(names(reg), function(model) {
    prediction <- align_prediction(reg[[model]], truth, model, "pm25_next", "y_pred")
    if (any(prediction < 0)) stop(model, " 的预测浓度不能为负。")
    row("regression", model, "pm25_next", regression_scores(truth$pm25_next, prediction))
  })
  classification <- lapply(names(clf), function(model) {
    outcome <- definitions$outcome[definitions$model %in% model]
    threshold <- thresholds$threshold[thresholds$model %in% model]
    if (length(outcome) != 1L ||
        !outcome %in% c("high_pm25_next", "high150_pm25_next")) {
      stop(model, " 缺少唯一且正确的分类目标。")
    }
    if (length(threshold) != 1L || !is.numeric(threshold) ||
        !is.finite(threshold) || threshold < 0 || threshold > 1) {
      stop(model, " 缺少唯一且有效的报警概率阈值。")
    }
    probability <- align_prediction(clf[[model]], truth, model, outcome, "y_prob")
    if (any(probability < 0 | probability > 1)) stop(model, " 的概率不在 [0, 1] 内。")
    row("classification", model, outcome,
        classification_scores(truth[[outcome]], probability, threshold))
  })

  results <- do.call(rbind, c(regression, classification))
  filename <- if (split == "validation") "final_metrics.csv" else "final_metrics_test.csv"
  output <- file.path(config$DIR_TABLES, filename)
  write.csv(results, output, row.names = FALSE)
  cat("已输出 ", nrow(results), " 行指标到 ", output, "\n", sep = "")
  invisible(results)
}

evaluation_args <- if (sys.nframe() == 0L) commandArgs(trailingOnly = TRUE) else character()
if (length(evaluation_args) && !identical(evaluation_args, "--split=test")) {
  stop("用法：Rscript code/05_evaluate.R [--split=test]")
}
evaluate_project(if (length(evaluation_args)) "test" else "validation")
