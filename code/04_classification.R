# 04_classification.R
# 输入：data/processed/daily_model.csv（issue #1 日表）
# 依赖：00_config.R、data/processed/daily_model.csv、pROC

# 模型：
#   C1  logit(high_pm25_next)    ~ pm25_today + 月份            （基准：当天浓度 + 日历）
#   C2  logit(high_pm25_next)    ~ pm25_today + 月份 + 气象 + 风向 + 雨雪候选（主模型）
#   C3  logit(high150_pm25_next) ~ pm25_today + 月份 + 气象 + 风向 + 雨雪候选（敏感性：重污染口径）
#   注：风向使用 NW/NE/SE 三个小时占比，wind_cv_share 作为参照类别不进入公式；
#       四列风向占比之和为 1，若全部进入会产生完全共线性。
# 拟合方式：标准二元 Logistic 回归（glm, family = binomial），不做正则化、不加类别权重。
# 输出：
#   outputs/models/clf_c1.rds / clf_c2.rds / clf_c3.rds
#       列表：model = glm 对象；另含 outcome、formula、features、threshold 等元数据
#   outputs/predictions/clf_c1.csv / clf_c2.csv / clf_c3.csv
#       列：model, split, target_date, y_true, y_prob
#   outputs/tables/clf_threshold.csv      验证集阈值扫描明细（含 selected 标记）
#   outputs/tables/clf_metrics.csv        各模型 × train/validation 的判别 / 阈值指标
#   outputs/tables/clf_calibration.csv    验证集校准分箱
#   outputs/tables/clf_coef_or.csv        系数、OR 及 95% Wald 置信区间
#   outputs/tables/clf_scenario.csv       概率场景表（月份 × 当天浓度分位）
#   outputs/figures/clf_roc_pr.png        ROC / PR 曲线
#   outputs/figures/clf_calibration.png   校准曲线
#   outputs/figures/clf_threshold_c2.png  阈值—指标曲线（C2）
#
# 测试入口（仅显式指定 --split=test 时；测试产物单独保存，不被默认运行覆盖）：
#   outputs/predictions/clf_c1_test.csv / clf_c2_test.csv / clf_c3_test.csv
#       列同 clf_*.csv，仅含 2014 test 行
#   outputs/tables/clf_test_metrics.csv   仅 2014 test 指标
#   默认命令：Rscript code/04_classification.R
#   测试命令：Rscript code/04_classification.R --split=test

# ============================================================
# 0. 加载配置、检查运行环境
# ============================================================
if (!exists("MIN_HOURS")) {
  source("code/00_config.R")
}

MODEL_FILE <- file.path(DIR_PROCESSED, "daily_model.csv")
if (!file.exists(MODEL_FILE)) {
  stop("找不到日表：", MODEL_FILE,
       "\n请先在仓库根目录运行：Rscript code/01_prepare_daily.R")
}

for (d in c(DIR_MODELS, DIR_PREDICTIONS, DIR_TABLES, DIR_FIGURES)) {
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
}

suppressPackageStartupMessages(library(pROC))

# ---- 本脚本的可调开关 ----
# 测试集入口：默认 FALSE，仅运行 train + validation；必须显式传 --split=test 才评估 2014。
# 测试预测和测试指标单独保存为 clf_*_test.csv / clf_test_metrics.csv，默认运行不会覆盖它们。
cli_args <- commandArgs(trailingOnly = TRUE)
bad_args <- setdiff(cli_args, "--split=test")
if (length(bad_args) > 0) {
  stop("未知参数：", paste(bad_args, collapse = " "),
       "\n用法：Rscript code/04_classification.R [--split=test]")
}
RUN_TEST <- "--split=test" %in% cli_args
# 阈值规则："f1"或 "recall80"（召回率 >= MIN_RECALL 下取精确率最高）。
THRESHOLD_RULE <- "recall80"
MIN_RECALL <- 0.80
THRESHOLD_GRID <- seq(0.01, 0.99, by = 0.01)

# ============================================================
# 1. 读取日表并核对数据契约
#    目的：在建模前确认列名、样本量、日期配对、划分与标签都符合 01 的口径；
#          任何一项不通过就直接停止，避免用错数据继续算。
# ============================================================
dat <- read.csv(MODEL_FILE, stringsAsFactors = FALSE)

need_cols <- c(
  "feature_date", "target_date", "split",
  "pm25_today", "valid_hours_today", "valid_hours_target",
  "pm25_next", "high_pm25_next", "high150_pm25_next",
  "month", "TEMP", "DEWP", "PRES", "Iws",
  "wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share",
  "rain_acc_hours_max", "snow_acc_hours_max"
)
stopifnot(
  all(need_cols %in% names(dat)),
  !anyNA(dat[, need_cols])
)

dat$feature_date <- as.Date(dat$feature_date)
dat$target_date  <- as.Date(dat$target_date)

expected_split <- ifelse(
  as.integer(format(dat$target_date, "%Y")) %in% SPLIT_TRAIN, "train",
  ifelse(as.integer(format(dat$target_date, "%Y")) == SPLIT_VALID, "validation",
         ifelse(as.integer(format(dat$target_date, "%Y")) == SPLIT_TEST, "test", NA_character_))
)

stopifnot(
  all(as.integer(dat$target_date - dat$feature_date) == 1L),          # 必须恰好晚一天
  !anyDuplicated(dat$feature_date),                                   # 特征日不重复
  all(dat$split %in% c("train", "validation", "test")),
  all(dat$split == expected_split),                                   # 划分严格按目标日年份
  all(dat$high_pm25_next    == as.integer(dat$pm25_next > TH_MAIN)),  # 标签与阈值一致
  all(dat$high150_pm25_next == as.integer(dat$pm25_next > TH_EXTRA)),
  all(dat$valid_hours_today  >= MIN_HOURS),                           # 有效小时门槛
  all(dat$valid_hours_target >= MIN_HOURS),
  all(dat$month == as.integer(format(dat$feature_date, "%m")))
)

win_cols <- c("wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share")
stopifnot(
  all(as.matrix(dat[, win_cols]) >= 0 & as.matrix(dat[, win_cols]) <= 1),  # 风向占比范围
  all(abs(rowSums(dat[, win_cols]) - 1) < 1e-9),                             # 四风向占比和为 1
  all(dat$rain_acc_hours_max >= 0),                                          # 雨/雪累计读数非负
  all(dat$snow_acc_hours_max >= 0)
)

if (!RUN_TEST && any(dat$split == "test")) {
  message("提示：默认只运行 train + validation；如需评估 2014 test，请显式运行：Rscript code/04_classification.R --split=test")
}

# ============================================================
# 2. 特征准备与防泄漏
#    特征白名单只含预测时已知的字段；次日浓度、标签、次日有效小时数都不得进入模型。
#    月份按分类变量处理（factor 1..12），基准水平为 1 月。
#    新增：
#      - 风向：wind_nw_share / wind_ne_share / wind_se_share 进入模型，
#              wind_cv_share 作为参照类别不进入公式（四列之和为 1，全放会共线）
#      - 雨雪：rain_acc_hours_max / snow_acc_hours_max 为当天 Ir / Is 最大累计读数，
#              是候选天气字段，预测时已知；原始字段不是毫米降水量，解读时需注意口径
# ============================================================
FEAT_WHITELIST <- c(
  "pm25_today", "month", "TEMP", "DEWP", "PRES", "Iws",
  "wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share",
  "rain_acc_hours_max", "snow_acc_hours_max"
)
FORBIDDEN      <- c("pm25_next", "high_pm25_next", "high150_pm25_next",
                    "valid_hours_target", "valid_hours_today")

FEAT_WIND   <- c("wind_nw_share", "wind_ne_share", "wind_se_share")
FEAT_PRECIP <- c("rain_acc_hours_max", "snow_acc_hours_max")
model_features <- list(
  C1 = c("pm25_today", "month"),
  C2 = c("pm25_today", "month", "TEMP", "DEWP", "PRES", "Iws", FEAT_WIND, FEAT_PRECIP),
  C3 = c("pm25_today", "month", "TEMP", "DEWP", "PRES", "Iws", FEAT_WIND, FEAT_PRECIP)
)

stopifnot(
  all(vapply(model_features, function(f) all(f %in% FEAT_WHITELIST), logical(1))),
  length(intersect(unlist(model_features), FORBIDDEN)) == 0
)

dat$month_f <- factor(dat$month, levels = 1:12)

# ============================================================
# 3. 模型定义与拟合
#    全部使用标准逻辑回归，只在 train 集拟合。
# ============================================================
formulas <- list(
  C1 = high_pm25_next    ~ pm25_today + month_f,
  C2 = high_pm25_next    ~ pm25_today + month_f + TEMP + DEWP + PRES + Iws +
                           wind_nw_share + wind_ne_share + wind_se_share +
                           rain_acc_hours_max + snow_acc_hours_max,
  C3 = high150_pm25_next ~ pm25_today + month_f + TEMP + DEWP + PRES + Iws +
                           wind_nw_share + wind_ne_share + wind_se_share +
                           rain_acc_hours_max + snow_acc_hours_max
)
outcomes <- c(
  C1 = "high_pm25_next",
  C2 = "high_pm25_next",
  C3 = "high150_pm25_next"
)
model_ids <- names(formulas)

train_dat <- dat[dat$split == "train", ]
stopifnot(nrow(train_dat) > 0)

mods <- lapply(model_ids, function(id) {
  fit <- glm(formulas[[id]], data = train_dat, family = binomial())
  if (!fit$converged) warning("模型 ", id, " 未收敛，请检查")
  fit
})
names(mods) <- model_ids

# ============================================================
# 4. 预测：默认只生成 train + validation；test 仅在显式 --split=test 时单独生成
#    测试集预测单独保存到 clf_*_test.csv，默认运行不会读取或覆盖测试产物。
# ============================================================
make_preds <- function(d, id) {
  d <- d
  d$y_prob <- predict(mods[[id]], newdata = d, type = "response")
  d$y_true <- d[[outcomes[[id]]]]
  out <- data.frame(
    model       = id,
    split       = d$split,
    target_date = format(d$target_date, "%Y-%m-%d"),
    y_true      = as.integer(d$y_true),
    y_prob      = as.numeric(d$y_prob),
    stringsAsFactors = FALSE
  )
  out <- out[order(out$target_date), ]
  rownames(out) <- NULL
  out
}

pred_dat <- dat[dat$split %in% c("train", "validation"), ]
preds <- lapply(model_ids, function(id) make_preds(pred_dat, id))
names(preds) <- model_ids

test_preds <- NULL
if (RUN_TEST) {
  test_dat <- dat[dat$split == "test", ]
  test_preds <- lapply(model_ids, function(id) make_preds(test_dat, id))
  names(test_preds) <- model_ids
}

# ============================================================
# 5. 阈值扫描与选择
#    只在 validation 集上扫描；每个模型独立选阈值。
#    选中行用 selected = 1 标记，供 frozen.md 记录后锁定。
# ============================================================
conf_stats <- function(y, p, thr) {
  pred <- as.integer(p >= thr)
  tp <- sum(pred == 1L & y == 1L)
  fp <- sum(pred == 1L & y == 0L)
  fn <- sum(pred == 0L & y == 1L)
  tn <- sum(pred == 0L & y == 0L)

  precision <- if (tp + fp > 0) tp / (tp + fp) else NA_real_
  recall    <- if (tp + fn > 0) tp / (tp + fn) else NA_real_
  f1        <- if (!is.na(precision) && !is.na(recall) && (precision + recall) > 0) {
    2 * precision * recall / (precision + recall)
  } else NA_real_
  specificity <- if (tn + fp > 0) tn / (tn + fp) else NA_real_
  fpr         <- if (tn + fp > 0) fp / (tn + fp) else NA_real_
  prevalence  <- mean(y == 1L)
  alert_rate  <- (tp + fp) / length(y)
  lift        <- if (!is.na(precision) && prevalence > 0) precision / prevalence else NA_real_

  c(tp = tp, fp = fp, fn = fn, tn = tn,
    precision = precision, recall = recall, f1 = f1,
    specificity = specificity, fpr = fpr,
    alert_rate = alert_rate, lift = lift)
}

scan_threshold <- function(y, p, grid) {
  rows <- lapply(grid, function(th) {
    s <- conf_stats(y, p, th)
    data.frame(
      threshold = th,
      tp = as.integer(s[["tp"]]), fp = as.integer(s[["fp"]]),
      fn = as.integer(s[["fn"]]), tn = as.integer(s[["tn"]]),
      precision = s[["precision"]], recall = s[["recall"]],
      f1 = s[["f1"]], specificity = s[["specificity"]], fpr = s[["fpr"]],
      alert_rate = s[["alert_rate"]], lift = s[["lift"]],
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, rows)
}

# 选择规则：f1 = F1 最大，并列取召回率更高；recall80 = 召回率 >= MIN_RECALL 下取精确率最高
pick_threshold <- function(tab, rule = "f1", min_recall = 0.80) {
  if (rule == "recall80") {
    cand <- which(!is.na(tab$precision) & !is.na(tab$recall) & tab$recall >= min_recall)
    if (length(cand) == 0) stop("没有阈值满足 recall >= ", min_recall)
    cand[order(-tab$precision[cand], -tab$recall[cand], -tab$threshold[cand])][1]
  } else {
    cand <- which(!is.na(tab$f1) & !is.na(tab$precision) & !is.na(tab$recall))
    cand[order(-tab$f1[cand], -tab$recall[cand], -tab$threshold[cand])][1]
  }
}

threshold_tables <- list()
selected_thresholds <- list()

for (id in model_ids) {
  val <- preds[[id]][preds[[id]]$split == "validation", ]
  tab <- scan_threshold(val$y_true, val$y_prob, THRESHOLD_GRID)
  tab$model <- id

  sel_idx <- pick_threshold(tab, rule = THRESHOLD_RULE, min_recall = MIN_RECALL)
  tab$selected <- 0L
  tab$selected[sel_idx] <- 1L

  threshold_tables[[id]] <- tab
  selected_thresholds[[id]] <- tab[sel_idx, ]
}

threshold_all <- do.call(rbind, threshold_tables)
threshold_all <- threshold_all[, c("model", "threshold", "selected",
                                   "tp", "fp", "fn", "tn",
                                   "precision", "recall", "f1",
                                   "specificity", "fpr", "alert_rate", "lift")]
rownames(threshold_all) <- NULL

# ---- 两套阈值方案并列：最大 F1 vs 召回率 >= MIN_RECALL 下最高精确率 ----
# 当前团队选择由 THRESHOLD_RULE 决定。
chosen_scheme <- if (THRESHOLD_RULE == "f1") "max_f1" else THRESHOLD_RULE
threshold_scheme_rows <- list()
for (id in model_ids) {
  tab <- threshold_tables[[id]]
  for (scheme in c("max_f1", "recall80")) {
    rule <- if (scheme == "max_f1") "f1" else scheme
    idx <- pick_threshold(tab, rule = rule, min_recall = MIN_RECALL)
    r <- tab[idx, ]
    threshold_scheme_rows[[length(threshold_scheme_rows) + 1L]] <- data.frame(
      model       = id,
      scheme      = scheme,
      threshold   = r$threshold,
      tp          = as.integer(r$tp),
      fp          = as.integer(r$fp),
      fn          = as.integer(r$fn),
      tn          = as.integer(r$tn),
      precision   = r$precision,
      recall      = r$recall,
      f1          = r$f1,
      specificity = r$specificity,
      fpr         = r$fpr,
      alert_rate  = r$alert_rate,
      lift        = r$lift,
      team_selected = as.integer(scheme == chosen_scheme),
      stringsAsFactors = FALSE
    )
  }
}
threshold_schemes <- do.call(rbind, threshold_scheme_rows)
rownames(threshold_schemes) <- NULL

# ============================================================
# 6. 判别与阈值指标
#    AUC / PR-AUC / Brier 与选定阈值下的混淆矩阵、精确率、召回率、lift。
#    同时输出 0.5 作为参照，便于说明阈值选择的效果。
# ============================================================
pr_points <- function(y, p) {
  ord <- order(p, decreasing = TRUE)
  y <- y[ord]
  p <- p[ord]
  tp <- cumsum(y == 1L)
  fp <- cumsum(y == 0L)
  data.frame(
    recall    = tp / sum(y == 1L),
    precision = tp / (tp + fp)
  )
}

pr_auc_ap <- function(y, p) {
  pts <- pr_points(y, p)
  sum(diff(c(0, pts$recall)) * pts$precision)
}

auc_roc <- function(y, p) {
  as.numeric(auc(roc(y, p, levels = c(0, 1), direction = "<", quiet = TRUE)))
}

build_metric_row <- function(id, sp, dsub, sel) {
  y <- dsub$y_true
  p <- dsub$y_prob
  s_sel <- conf_stats(y, p, sel$threshold)
  s_05  <- conf_stats(y, p, 0.50)
  data.frame(
    model       = id,
    outcome     = outcomes[[id]],
    split       = sp,
    n           = nrow(dsub),
    positives   = sum(y == 1L),
    prevalence  = mean(y == 1L),
    auc         = auc_roc(y, p),
    pr_auc      = pr_auc_ap(y, p),
    brier       = mean((p - y)^2),
    threshold   = sel$threshold,
    precision   = s_sel[["precision"]],
    recall      = s_sel[["recall"]],
    f1          = s_sel[["f1"]],
    specificity = s_sel[["specificity"]],
    fpr         = s_sel[["fpr"]],
    alert_rate  = s_sel[["alert_rate"]],
    lift        = s_sel[["lift"]],
    tp          = as.integer(s_sel[["tp"]]),
    fp          = as.integer(s_sel[["fp"]]),
    fn          = as.integer(s_sel[["fn"]]),
    tn          = as.integer(s_sel[["tn"]]),
    precision_05 = s_05[["precision"]],
    recall_05    = s_05[["recall"]],
    f1_05        = s_05[["f1"]],
    alert_rate_05 = s_05[["alert_rate"]],
    stringsAsFactors = FALSE
  )
}

metric_rows <- list()
for (id in model_ids) {
  sel <- selected_thresholds[[id]]
  for (sp in unique(preds[[id]]$split)) {
    dsub <- preds[[id]][preds[[id]]$split == sp, ]
    metric_rows[[length(metric_rows) + 1L]] <- build_metric_row(id, sp, dsub, sel)
  }
}
metrics <- do.call(rbind, metric_rows)
rownames(metrics) <- NULL

test_metrics <- NULL
if (RUN_TEST && !is.null(test_preds)) {
  test_metric_rows <- list()
  for (id in model_ids) {
    dsub <- test_preds[[id]]
    test_metric_rows[[length(test_metric_rows) + 1L]] <-
      build_metric_row(id, "test", dsub, selected_thresholds[[id]])
  }
  test_metrics <- do.call(rbind, test_metric_rows)
  rownames(test_metrics) <- NULL
}

# ============================================================
# 6b. 特征消融（同一批 validation 357 日、同一 >60 标签）
#     顺序：原气象模型 → 加风向 → 分别加降雨、降雪 → 对照当前全特征 C2。
#     全部只在 train 拟合，在同一批 validation 日期上计算 AUC / PR-AUC / Brier。
# ============================================================
val_ab <- dat[dat$split == "validation", ]
stopifnot(
  nrow(val_ab) == 357L,
  setequal(format(val_ab$target_date, "%Y-%m-%d"),
           preds[["C2"]]$target_date[preds[["C2"]]$split == "validation"])
)

ablation_specs <- list(
  "原气象模型" = c("pm25_today", "month_f", "TEMP", "DEWP", "PRES", "Iws"),
  "加风向" = c("pm25_today", "month_f", "TEMP", "DEWP", "PRES", "Iws",
              "wind_nw_share", "wind_ne_share", "wind_se_share"),
  "加风向+降雨" = c("pm25_today", "month_f", "TEMP", "DEWP", "PRES", "Iws",
                  "wind_nw_share", "wind_ne_share", "wind_se_share",
                  "rain_acc_hours_max"),
  "加风向+降雪" = c("pm25_today", "month_f", "TEMP", "DEWP", "PRES", "Iws",
                  "wind_nw_share", "wind_ne_share", "wind_se_share",
                  "snow_acc_hours_max"),
  "全特征 C2" = c("pm25_today", "month_f", "TEMP", "DEWP", "PRES", "Iws",
                 "wind_nw_share", "wind_ne_share", "wind_se_share",
                 "rain_acc_hours_max", "snow_acc_hours_max")
)

ablation_rows <- list()
for (nm in names(ablation_specs)) {
  feats <- ablation_specs[[nm]]
  f_ab <- as.formula(paste("high_pm25_next ~", paste(feats, collapse = " + ")))
  fit_ab <- glm(f_ab, data = train_dat, family = binomial())
  p_ab <- predict(fit_ab, newdata = val_ab, type = "response")
  y_ab <- val_ab$high_pm25_next
  ablation_rows[[length(ablation_rows) + 1L]] <- data.frame(
    model     = nm,
    features  = paste(feats, collapse = " + "),
    n         = nrow(val_ab),
    positives = sum(y_ab == 1L),
    auc       = auc_roc(y_ab, p_ab),
    pr_auc    = pr_auc_ap(y_ab, p_ab),
    brier     = mean((p_ab - y_ab)^2),
    stringsAsFactors = FALSE
  )
}
ablation_all <- do.call(rbind, ablation_rows)
rownames(ablation_all) <- NULL

# ============================================================
# 7. 校准分箱（validation）
#    按预测概率的十分位分箱，比较平均预测概率与实际发生率，用于画校准曲线。
# ============================================================
calibration_table <- function(y, p, bins = 10) {
  br <- unique(quantile(p, probs = seq(0, 1, length.out = bins + 1), na.rm = TRUE))
  if (length(br) < 3) {
    br <- seq(min(p), max(p), length.out = bins + 1)
    br <- unique(br)
  }
  grp <- cut(p, breaks = br, include.lowest = TRUE)
  out <- data.frame(
    n         = as.integer(table(grp)),
    mean_pred = as.numeric(tapply(p, grp, mean)),
    obs_rate  = as.numeric(tapply(y, grp, mean)),
    stringsAsFactors = FALSE
  )
  out <- out[out$n > 0, ]
  out$bin <- seq_len(nrow(out))
  rownames(out) <- NULL
  out[, c("bin", "n", "mean_pred", "obs_rate")]
}

cal_tables <- lapply(model_ids, function(id) {
  val <- preds[[id]][preds[[id]]$split == "validation", ]
  cal <- calibration_table(val$y_true, val$y_prob, bins = 10)
  cal$model <- id
  cal[, c("model", "bin", "n", "mean_pred", "obs_rate")]
})
names(cal_tables) <- model_ids
calibration_all <- do.call(rbind, cal_tables)
rownames(calibration_all) <- NULL

# ============================================================
# 8. 系数与 OR 表
#    标准 Logistic 系数取 exp 得 OR，Wald 95% CI：exp(β ± 1.96·SE)。
# ============================================================
coef_or_table <- function(fit, id) {
  s <- summary(fit)$coefficients
  est <- s[, "Estimate"]
  se  <- s[, "Std. Error"]
  z   <- est / se
  out <- data.frame(
    model       = id,
    term        = rownames(s),
    estimate    = est,
    std_error   = se,
    or          = exp(est),
    or_low      = exp(est - qnorm(0.975) * se),
    or_high     = exp(est + qnorm(0.975) * se),
    z           = z,
    p_value     = 2 * pnorm(-abs(z)),
    stringsAsFactors = FALSE
  )
  rownames(out) <- NULL
  out
}

coef_or_all <- do.call(rbind, lapply(model_ids, function(id) coef_or_table(mods[[id]], id)))
rownames(coef_or_all) <- NULL

# ============================================================
# 9. 概率场景表
#    固定月份（1 月与 7 月）、气象/风向/雨雪取训练集该月均值，改变当天 PM2.5 浓度，
#    输出 C2 的次日 >60 概率与 C3 的次日 >150 概率，用于模型解读。
#    注：wind_cv_share 一并输出用于展示，但不进入模型公式（模型以 cv 为参照）。
# ============================================================
wx_cols <- c("TEMP", "DEWP", "PRES", "Iws",
             "wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share",
             "rain_acc_hours_max", "snow_acc_hours_max")
month_means <- aggregate(train_dat[, wx_cols], by = list(month = train_dat$month), FUN = mean)
pm_vals <- as.numeric(round(quantile(train_dat$pm25_today, probs = c(0.25, 0.50, 0.75, 0.90)), 1))

scen_rows <- list()
for (m in c(1L, 7L)) {
  wm <- month_means[month_means$month == m, ]
  if (nrow(wm) == 0) next
  for (pv in pm_vals) {
    nd <- data.frame(
      pm25_today = pv,
      month_f    = factor(m, levels = 1:12),
      TEMP       = wm$TEMP,
      DEWP       = wm$DEWP,
      PRES       = wm$PRES,
      Iws        = wm$Iws,
      wind_nw_share = wm$wind_nw_share,
      wind_ne_share = wm$wind_ne_share,
      wind_se_share = wm$wind_se_share,
      wind_cv_share = wm$wind_cv_share,
      rain_acc_hours_max = wm$rain_acc_hours_max,
      snow_acc_hours_max = wm$snow_acc_hours_max
    )
    p60  <- predict(mods[["C2"]], newdata = nd, type = "response")
    p150 <- predict(mods[["C3"]], newdata = nd, type = "response")
    scen_rows[[length(scen_rows) + 1L]] <- data.frame(
      month        = m,
      pm25_today   = pv,
      TEMP         = wm$TEMP,
      DEWP         = wm$DEWP,
      PRES         = wm$PRES,
      Iws          = wm$Iws,
      wind_nw_share = wm$wind_nw_share,
      wind_ne_share = wm$wind_ne_share,
      wind_se_share = wm$wind_se_share,
      wind_cv_share = wm$wind_cv_share,
      rain_acc_hours_max = wm$rain_acc_hours_max,
      snow_acc_hours_max = wm$snow_acc_hours_max,
      prob_high60  = as.numeric(p60),
      prob_high150 = as.numeric(p150),
      stringsAsFactors = FALSE
    )
  }
}
scenario_all <- do.call(rbind, scen_rows)
rownames(scenario_all) <- NULL

# ============================================================
# 10. 保存模型与表格
# ============================================================
for (id in model_ids) {
  saveRDS(
    list(
      model          = mods[[id]],
      model_id       = id,
      outcome        = outcomes[[id]],
      formula        = formulas[[id]],
      features       = model_features[[id]],
      threshold      = selected_thresholds[[id]]$threshold,
      threshold_rule = THRESHOLD_RULE,
      train_rows     = nrow(train_dat),
      validation_rows = sum(dat$split == "validation"),
      note           = "标准 Logistic 回归（glm binomial），未做正则化/加权；阈值在 validation 上选定"
    ),
    file = file.path(DIR_MODELS, paste0("clf_", tolower(id), ".rds"))
  )
}

for (id in model_ids) {
  write.csv(
    preds[[id]],
    file = file.path(DIR_PREDICTIONS, paste0("clf_", tolower(id), ".csv")),
    row.names = FALSE
  )
}

if (RUN_TEST) {
  for (id in model_ids) {
    write.csv(
      test_preds[[id]],
      file = file.path(DIR_PREDICTIONS, paste0("clf_", tolower(id), "_test.csv")),
      row.names = FALSE
    )
  }
  write.csv(test_metrics, file.path(DIR_TABLES, "clf_test_metrics.csv"), row.names = FALSE)
}

write.csv(threshold_all,   file.path(DIR_TABLES, "clf_threshold.csv"),   row.names = FALSE)
write.csv(threshold_schemes, file.path(DIR_TABLES, "clf_threshold_schemes.csv"), row.names = FALSE)
write.csv(ablation_all,    file.path(DIR_TABLES, "clf_feature_ablation.csv"), row.names = FALSE)
write.csv(metrics,         file.path(DIR_TABLES, "clf_metrics.csv"),     row.names = FALSE)
write.csv(calibration_all, file.path(DIR_TABLES, "clf_calibration.csv"), row.names = FALSE)
write.csv(coef_or_all,     file.path(DIR_TABLES, "clf_coef_or.csv"),     row.names = FALSE)
write.csv(scenario_all,    file.path(DIR_TABLES, "clf_scenario.csv"),    row.names = FALSE)

dir.create("docs/examples", recursive = TRUE, showWarnings = FALSE)
replay_example <- preds[["C2"]][
  preds[["C2"]]$split == "validation" &
    preds[["C2"]]$target_date %in% c("2013-01-01", "2013-01-02", "2013-01-03"),
]
replay_example <- replay_example[order(replay_example$target_date), ]
write.csv(replay_example, "docs/examples/clf_replay_example.csv", row.names = FALSE)

# ============================================================
# 11. 绘图
#     图内使用英文标注，避免 Windows 下中文字体缺失导致乱码。
# ============================================================
plot_cols <- c(C1 = "grey", C2 = "orange", C3 = "purple")
sch2 <- threshold_schemes[threshold_schemes$model == "C2", ]
sch2 <- sch2[match(c("max_f1", "recall80"), sch2$scheme), ]
sch3 <- threshold_schemes[threshold_schemes$model == "C3", ]
sch3 <- sch3[match(c("max_f1", "recall80"), sch3$scheme), ]
scheme_cols <- c(max_f1 = "#1f77b4", recall80 = "#d62728")

# ---- 图 1：ROC 与 PR 曲线（2×2）----
png(file.path(DIR_FIGURES, "clf_roc_pr.png"), width = 1800, height = 1500, res = 150)
par(mfrow = c(2, 2), mar = c(4.5, 4.5, 3, 1))

plot_roc_panel <- function(ids, title) {
  first <- TRUE
  leg <- character(0)
  for (id in ids) {
    dsub <- preds[[id]][preds[[id]]$split == "validation", ]
    r <- roc(dsub$y_true, dsub$y_prob, levels = c(0, 1), direction = "<", quiet = TRUE)
    if (first) {
      plot(1 - r$specificities, r$sensitivities, type = "l",
           col = plot_cols[[id]], lwd = 2, xlim = c(0, 1), ylim = c(0, 1),
           xlab = "1 - Specificity", ylab = "Sensitivity", main = title)
      abline(a = 0, b = 1, lty = 3, col = "grey50")
      first <- FALSE
    } else {
      lines(1 - r$specificities, r$sensitivities, col = plot_cols[[id]], lwd = 2)
    }
    leg <- c(leg, sprintf("%s AUC=%.3f", id, as.numeric(auc(r))))
  }
  legend("bottomright", legend = leg, col = plot_cols[ids], lwd = 2, bty = "n", cex = 0.9)
}

plot_pr_panel <- function(ids, title) {
  first <- TRUE
  leg <- character(0)
  prev <- NA_real_
  for (id in ids) {
    dsub <- preds[[id]][preds[[id]]$split == "validation", ]
    # 只取一条曲线；C1/C2 共享同一结果，prev 取该结果在 validation 的阳性率
    if (is.na(prev)) prev <- mean(dsub$y_true == 1L)
    pts <- pr_points(dsub$y_true, dsub$y_prob)
    if (first) {
      plot(pts$recall, pts$precision, type = "l", col = plot_cols[[id]], lwd = 2,
           xlim = c(0, 1), ylim = c(0, 1),
           xlab = "Recall", ylab = "Precision", main = title)
      abline(h = prev, lty = 2, col = "grey50")
      first <- FALSE
    } else {
      lines(pts$recall, pts$precision, col = plot_cols[[id]], lwd = 2)
    }
    leg <- c(leg, sprintf("%s PR-AUC=%.3f", id, pr_auc_ap(dsub$y_true, dsub$y_prob)))
  }
  legend("bottomleft", legend = leg, col = plot_cols[ids], lwd = 2, bty = "n", cex = 0.9)
}

plot_roc_panel(c("C1", "C2"), "ROC: next-day PM2.5 > 60 (validation)")
plot_pr_panel(c("C1", "C2"), "PR: next-day PM2.5 > 60 (validation)")
plot_roc_panel(c("C3"), "ROC: next-day PM2.5 > 150 (validation)")
plot_pr_panel(c("C3"), "PR: next-day PM2.5 > 150 (validation)")
dev.off()

# ---- 图 2：校准曲线 ----
png(file.path(DIR_FIGURES, "clf_calibration.png"), width = 1600, height = 750, res = 150)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3, 1))

plot_cal_panel <- function(ids, title) {
  first <- TRUE
  leg <- character(0)
  for (id in ids) {
    cal <- calibration_all[calibration_all$model == id, ]
    if (first) {
      plot(cal$mean_pred, cal$obs_rate, type = "b", pch = 19, lwd = 2,
           col = plot_cols[[id]], xlim = c(0, 1), ylim = c(0, 1),
           xlab = "Predicted probability", ylab = "Observed event rate", main = title)
      abline(a = 0, b = 1, lty = 2, col = "grey50")
      first <- FALSE
    } else {
      lines(cal$mean_pred, cal$obs_rate, type = "b", pch = 19, lwd = 2,
            col = plot_cols[[id]])
    }
    leg <- c(leg, id)
  }
  legend("topleft", legend = leg, col = plot_cols[ids], lwd = 2, pch = 19, bty = "n", cex = 0.9)
}
plot_cal_panel(c("C1", "C2"), "Calibration: next-day PM2.5 > 60")
plot_cal_panel(c("C3"), "Calibration: next-day PM2.5 > 150")
dev.off()

# ---- 图 3：C2 阈值—指标曲线（两条方案竖线）+ 误差权衡 ----
png(file.path(DIR_FIGURES, "clf_threshold_c2.png"), width = 1800, height = 800, res = 150)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3, 1))

tab_c2 <- threshold_all[threshold_all$model == "C2", ]
matplot(tab_c2$threshold, cbind(tab_c2$precision, tab_c2$recall, tab_c2$f1),
        type = "l", lty = 1, lwd = 2,
        col = c("#1f77b4", "#2ca02c", "#d62728"), ylim = c(0, 1),
        xlab = "Probability threshold", ylab = "Metric",
        main = "C2 threshold scan (validation)")
thr_f1 <- sch2$threshold[sch2$scheme == "max_f1"]
thr_r80 <- sch2$threshold[sch2$scheme == "recall80"]
abline(v = thr_f1, lty = 2, col = "black", lwd = 2)
abline(v = thr_r80, lty = 3, col = "black", lwd = 2)
legend("bottomleft",
       legend = c("Precision", "Recall", "F1",
                  sprintf("max_f1 (thr=%.2f)", thr_f1),
                  sprintf("recall80 (thr=%.2f)", thr_r80)),
       col = c("#1f77b4", "#2ca02c", "#d62728", "black", "black"),
       lty = c(1, 1, 1, 2, 3), lwd = 2, bty = "n", cex = 0.8)

err_mat <- cbind(FP = sch2$fp, FN = sch2$fn)
rownames(err_mat) <- sch2$scheme
bp_err <- barplot(err_mat, beside = TRUE,
                  names.arg = c("FP", "FN"),
                  col = scheme_cols[sch2$scheme], border = NA,
                  ylim = c(0, max(err_mat) * 1.25),
                  ylab = "Count (days)", main = "C2 FP/FN by threshold scheme (validation)", las = 1)
text(bp_err, err_mat, labels = err_mat, pos = 3, cex = 0.85, xpd = NA)
legend("topright",
       legend = sprintf("%s (thr=%.2f)", sch2$scheme, sch2$threshold),
       fill = scheme_cols[sch2$scheme], border = NA, bty = "n", cex = 0.85)
dev.off()

# ---- 图 3b：C3 阈值—指标曲线（两条方案竖线）+ 误差权衡 ----
png(file.path(DIR_FIGURES, "clf_threshold_c3.png"), width = 1800, height = 800, res = 150)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3, 1))

tab_c3 <- threshold_all[threshold_all$model == "C3", ]
matplot(tab_c3$threshold, cbind(tab_c3$precision, tab_c3$recall, tab_c3$f1),
        type = "l", lty = 1, lwd = 2,
        col = c("#1f77b4", "#2ca02c", "#d62728"), ylim = c(0, 1),
        xlab = "Probability threshold", ylab = "Metric",
        main = "C3 threshold scan (validation)")
thr_f1_c3 <- sch3$threshold[sch3$scheme == "max_f1"]
thr_r80_c3 <- sch3$threshold[sch3$scheme == "recall80"]
abline(v = thr_f1_c3, lty = 2, col = "black", lwd = 2)
abline(v = thr_r80_c3, lty = 3, col = "black", lwd = 2)
legend("bottomleft",
       legend = c("Precision", "Recall", "F1",
                  sprintf("max_f1 (thr=%.2f)", thr_f1_c3),
                  sprintf("recall80 (thr=%.2f)", thr_r80_c3)),
       col = c("#1f77b4", "#2ca02c", "#d62728", "black", "black"),
       lty = c(1, 1, 1, 2, 3), lwd = 2, bty = "n", cex = 0.8)

err_mat_c3 <- cbind(FP = sch3$fp, FN = sch3$fn)
rownames(err_mat_c3) <- sch3$scheme
bp_err_c3 <- barplot(err_mat_c3, beside = TRUE,
                     names.arg = c("FP", "FN"),
                     col = scheme_cols[sch3$scheme], border = NA,
                     ylim = c(0, max(err_mat_c3) * 1.25),
                     ylab = "Count (days)",
                     main = "C3 FP/FN by threshold scheme (validation)", las = 1)
text(bp_err_c3, err_mat_c3, labels = err_mat_c3, pos = 3, cex = 0.85, xpd = NA)
legend("topright",
       legend = sprintf("%s (thr=%.2f)", sch3$scheme, sch3$threshold),
       fill = scheme_cols[sch3$scheme], border = NA, bty = "n", cex = 0.85)
dev.off()

# ---- 图 4：特征消融（validation >60）----
png(file.path(DIR_FIGURES, "clf_feature_ablation.png"), width = 2400, height = 850, res = 150)
par(mfrow = c(1, 3), mar = c(6.5, 4.5, 3, 1))

ablation_labels <- c("Orig. weather", "+ Wind", "+ Wind\n+ Rain", "+ Wind\n+ Snow", "Full\nC2")
ablation_cols <- c("#8c8c8c", "#2b6cb0", "#4292c6", "#6baed6", "#e67e22")
plot_ablation_bar <- function(values, ylab, title, ylim) {
  mids <- barplot(values, names.arg = ablation_labels, col = ablation_cols,
                  border = NA, las = 1, cex.names = 0.85,
                  ylim = ylim, ylab = ylab, main = title)
  text(mids, values, labels = sprintf("%.3f", values), pos = 3, cex = 0.8, xpd = NA)
}
plot_ablation_bar(ablation_all$auc, "AUC", "AUC", c(0, 1.12))
plot_ablation_bar(ablation_all$pr_auc, "PR-AUC", "PR-AUC", c(0, 1.12))
plot_ablation_bar(ablation_all$brier, "Brier score ", "Brier(lower is better)", c(0, max(ablation_all$brier) * 1.25))
dev.off()

# ============================================================
# 12. 控制台摘要
# ============================================================
cat("\n=== 04_classification.R 运行完成 ===\n")
cat("样本划分：\n")
print(table(dat$split))
cat("\n验证集判别指标：\n")
print(metrics[metrics$split == "validation",
              c("model", "outcome", "n", "prevalence", "auc", "pr_auc", "brier",
                "threshold", "precision", "recall", "f1", "lift", "tp", "fp", "fn", "tn")],
      row.names = FALSE)
cat("\n0.5 阈值参照（validation）：\n")
mval <- metrics[metrics$split == "validation", ]
print(data.frame(
  model = mval$model,
  precision_05 = mval$precision_05,
  recall_05 = mval$recall_05,
  f1_05 = mval$f1_05,
  alert_rate_05 = mval$alert_rate_05
), row.names = FALSE)
cat("\n阈值选择规则：", THRESHOLD_RULE,
    "；C1/C2/C3 选中阈值：",
    paste(sprintf("%s=%.2f", model_ids, sapply(model_ids, function(id) selected_thresholds[[id]]$threshold)),
          collapse = ", "), "\n")
cat("\n特征消融（validation，>60）：\n")
print(ablation_all[, c("model", "n", "positives", "auc", "pr_auc", "brier")], row.names = FALSE)
cat("\nC2 两套阈值方案（validation）：\n")
print(threshold_schemes[threshold_schemes$model == "C2",
                        c("scheme", "threshold", "tp", "fp", "fn", "tn",
                          "precision", "recall", "f1", "alert_rate", "lift")],
      row.names = FALSE)
if (RUN_TEST) {
  cat("\n2014 测试集指标（仅 --split=test 时输出，单独保存）：\n")
  print(test_metrics[, c("model", "outcome", "n", "prevalence", "auc", "pr_auc", "brier",
                         "threshold", "precision", "recall", "f1", "lift", "tp", "fp", "fn", "tn")],
        row.names = FALSE)
}
cat("\n测试集评估：", if (RUN_TEST) "已通过 --split=test 运行 2014 test（单独保存）" else "未运行（默认仅 train + validation）", "\n")
cat("\n输出文件已写入 outputs/models、outputs/predictions、outputs/tables、outputs/figures\n")
