# 01_prepare_daily.R
# 职责：原始小时表 -> 自然日汇总表 -> 日表（当天 -> 次日，可直接建模）。
# 输入：data/raw/PRSA_data_2010.1.1-2014.12.31.csv
# 输出：data/processed/daily_all.csv  —— 自然日汇总表：每个自然日一行
#       data/processed/daily_model.csv      —— 日表
#
# daily_all.csv 列说明：
#   date         自然日（YYYY-MM-DD）
#   valid_hours  当日有效 pm2.5 小时数
#   pm25         当日 PM2.5 日均浓度；valid_hours < MIN_HOURS 时为 NA（保留该行，供 EDA 统计缺失）
#   TEMP, DEWP, PRES, Iws  当日逐小时气象的日均值
#   wind_nw_share, wind_ne_share, wind_se_share, wind_cv_share  当日各风向小时占比（0-1，四列之和为 1）
#   rain_acc_hours_max  当日观测到的 Ir 最大累计读数（不是当天实际降雨小时数，可能含跨日累积）
#   snow_acc_hours_max  当日观测到的 Is 最大累计读数（不是当天实际降雪小时数，可能含跨日累积）
#
# daily_model.csv（日表）列说明：
#   feature_date        当天特征日期 t（YYYY-MM-DD）
#   target_date         预测对象日期 t+1
#   split               按 target_date 年份：train(2010-2012) / validation(2013) / test(2014)
#   pm25_today          当天 PM2.5 日均浓度
#   valid_hours_today   当天有效 pm2.5 小时数
#   valid_hours_target  目标日有效 pm2.5 小时数（质检用，不得进特征）
#   pm25_next           目标日 PM2.5 日均浓度
#   high_pm25_next      目标日是否 > TH_MAIN（60）：1 / 0
#   high150_pm25_next   目标日是否 > TH_EXTRA（150）：1 / 0（C3 敏感性口径）
#   month               当天月份（1-12，建模时按分类变量处理）
#   TEMP, DEWP, PRES, Iws  当天逐小时气象的日均值（预测时已知）
#   wind_nw_share, wind_ne_share, wind_se_share, wind_cv_share  当天各风向小时占比（预测时已知）
#   rain_acc_hours_max, snow_acc_hours_max  当天 Ir / Is 的最大累计读数（预测时已知，可能含跨日累积）
#
# 规则：特征日与目标日都必须满足 valid_hours >= MIN_HOURS，否则该样本整体剔除；
#       目标日缺失/无效时不得跨天配对。
# 依赖：00_config.R

# ============================================================
# 0. 环境准备：加载全局常量，确认在仓库根目录运行
# ============================================================
if (!exists("MIN_HOURS")) {
  source("code/00_config.R")
}

if (!file.exists(RAW_FILE)) {
  stop("找不到原始数据：", RAW_FILE,
       "\n请在仓库根目录运行：Rscript code/01_prepare_daily.R")
}

dir.create(DIR_PROCESSED, recursive = TRUE, showWarnings = FALSE)
dir.create(DIR_TABLES,    recursive = TRUE, showWarnings = FALSE)

# ============================================================
# 1. 读取原始小时表
# ============================================================
raw <- read.csv(RAW_FILE, stringsAsFactors = FALSE)
raw$date <- as.Date(sprintf("%04d-%02d-%02d", raw$year, raw$month, raw$day))

# 基本核对：行数、时间完整、无重复时间戳
stopifnot(
  nrow(raw) == 43824L,
  !anyNA(raw$date),
  !anyDuplicated(paste(raw$year, raw$month, raw$day, raw$hour))
)

# ============================================================
# 2. 按日汇总，生成自然日汇总表 daily_all.csv
#    规则：有效 pm2.5 小时数 >= MIN_HOURS 才计算日均，否则 pm25 记 NA；
#    保留全部自然日（含无效日），供 EDA 统计缺失，配对时再剔除。
# ============================================================
by_date <- split(raw, raw$date)

daily_all <- data.frame(
  date        = as.Date(names(by_date)),
  valid_hours = vapply(by_date, function(d) sum(!is.na(d$pm2.5)), integer(1), USE.NAMES = FALSE),
  pm25        = vapply(by_date, function(d) {
    if (sum(!is.na(d$pm2.5)) >= MIN_HOURS) mean(d$pm2.5, na.rm = TRUE) else NA_real_
  }, numeric(1), USE.NAMES = FALSE),
  TEMP        = vapply(by_date, function(d) mean(d$TEMP, na.rm = TRUE), numeric(1), USE.NAMES = FALSE),
  DEWP        = vapply(by_date, function(d) mean(d$DEWP, na.rm = TRUE), numeric(1), USE.NAMES = FALSE),
  PRES        = vapply(by_date, function(d) mean(d$PRES, na.rm = TRUE), numeric(1), USE.NAMES = FALSE),
  Iws         = vapply(by_date, function(d) mean(d$Iws,  na.rm = TRUE), numeric(1), USE.NAMES = FALSE),
  # 风向：各方向小时数占当天 24 小时的比例
  wind_nw_share = vapply(by_date, function(d) mean(d$cbwd == "NW"), numeric(1), USE.NAMES = FALSE),
  wind_ne_share = vapply(by_date, function(d) mean(d$cbwd == "NE"), numeric(1), USE.NAMES = FALSE),
  wind_se_share = vapply(by_date, function(d) mean(d$cbwd == "SE"), numeric(1), USE.NAMES = FALSE),
  wind_cv_share = vapply(by_date, function(d) mean(d$cbwd == "cv"), numeric(1), USE.NAMES = FALSE),
  # 降雨 / 降雪：当天累计小时数读数的最大值（不是毫米降水量，可能含跨日累积）
  rain_acc_hours_max = vapply(by_date, function(d) max(d$Ir), integer(1), USE.NAMES = FALSE),
  snow_acc_hours_max = vapply(by_date, function(d) max(d$Is), integer(1), USE.NAMES = FALSE),
  row.names   = NULL
)

# ============================================================
# 3. 生成日表 daily_model.csv：当天特征 t -> 目标日 t+1
#    只允许恰好相邻一天配对；任一方有效小时数不足都剔除
# ============================================================
# 当天（特征日）信息：预测时已知
today <- data.frame(
  feature_date      = daily_all$date,
  pm25_today        = daily_all$pm25,
  valid_hours_today = daily_all$valid_hours,
  TEMP              = daily_all$TEMP,
  DEWP              = daily_all$DEWP,
  PRES              = daily_all$PRES,
  Iws               = daily_all$Iws,
  wind_nw_share     = daily_all$wind_nw_share,
  wind_ne_share     = daily_all$wind_ne_share,
  wind_se_share     = daily_all$wind_se_share,
  wind_cv_share     = daily_all$wind_cv_share,
  rain_acc_hours_max = daily_all$rain_acc_hours_max,
  snow_acc_hours_max = daily_all$snow_acc_hours_max
)
today$target_date <- today$feature_date + 1L

# 次日（目标日）信息：仅作标签和质检，不得进入特征
tomorrow <- data.frame(
  target_date        = daily_all$date,
  pm25_next          = daily_all$pm25,
  valid_hours_target = daily_all$valid_hours
)

# 按 target_date 左连接，特征日的 target_date 找不到对应行即为无次日
paired <- merge(today, tomorrow, by = "target_date", all.x = TRUE, sort = FALSE)
paired <- paired[order(paired$feature_date), ]

# 排除计数：特征日无效；特征日有效但目标日无效或无次日
n_excl_feature <- sum(is.na(paired$pm25_today))
n_excl_target  <- sum(!is.na(paired$pm25_today) & is.na(paired$pm25_next))

# 仅保留特征日与目标日均有效的严格配对样本
daily_model <- paired[!is.na(paired$pm25_today) & !is.na(paired$pm25_next), ]

# 划分：按 target_date 的年份
target_year <- as.integer(format(daily_model$target_date, "%Y"))
daily_model$split <- ifelse(target_year %in% SPLIT_TRAIN, "train",
                  ifelse(target_year == SPLIT_VALID, "validation",
                  ifelse(target_year == SPLIT_TEST, "test", NA_character_)))

# 标签：次日浓度是否超过浓度阈值（严格大于）
daily_model$high_pm25_next    <- as.integer(daily_model$pm25_next > TH_MAIN)
daily_model$high150_pm25_next <- as.integer(daily_model$pm25_next > TH_EXTRA)

# 当天月份（建模时按分类变量处理）
daily_model$month <- as.integer(format(daily_model$feature_date, "%m"))

# 固定列顺序
daily_model <- daily_model[, c(
  "feature_date", "target_date", "split",
  "pm25_today", "valid_hours_today", "valid_hours_target",
  "pm25_next", "high_pm25_next", "high150_pm25_next",
  "month", "TEMP", "DEWP", "PRES", "Iws",
  "wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share",
  "rain_acc_hours_max", "snow_acc_hours_max"
)]
rownames(daily_model) <- NULL

# ============================================================
# 4. 自检：样本计数、日期对齐、标签有效性
# ============================================================
split_levels <- c("train", "validation", "test")
split_f      <- factor(daily_model$split, levels = split_levels)

split_n      <- as.integer(table(split_f))
split_pos60  <- as.integer(tapply(daily_model$high_pm25_next,    split_f, sum))
split_pos150 <- as.integer(tapply(daily_model$high150_pm25_next, split_f, sum))

wind_cols <- c("wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share")
precip_cols <- c("rain_acc_hours_max", "snow_acc_hours_max")

stopifnot(
  !anyDuplicated(daily_all$date),
  all(is.na(daily_all$pm25) == (daily_all$valid_hours < MIN_HOURS)),
  # 新增气象候选字段：无缺失、占比在 0-1 且和为 1、降雨/降雪读数为非负整数
  !anyNA(daily_all[, c(wind_cols, precip_cols)]),
  all(as.matrix(daily_all[, wind_cols]) >= 0 & as.matrix(daily_all[, wind_cols]) <= 1),
  all(abs(rowSums(daily_all[, wind_cols]) - 1) < 1e-9),
  all(daily_all$rain_acc_hours_max >= 0L),
  all(daily_all$snow_acc_hours_max >= 0L),
  # 日表：无重复特征日、严格相邻一天、划分与标签合法
  !anyDuplicated(daily_model$feature_date),
  all(as.integer(daily_model$target_date - daily_model$feature_date) == 1L),
  all(daily_model$split %in% split_levels),
  all(!is.na(daily_model$high_pm25_next)    & daily_model$high_pm25_next    %in% c(0L, 1L)),
  all(!is.na(daily_model$high150_pm25_next) & daily_model$high150_pm25_next %in% c(0L, 1L)),
  # 日表新增字段无缺失，且与特征日在 daily_all 中的值一致
  !anyNA(daily_model[, c(wind_cols, precip_cols)]),
  all(daily_model[, wind_cols] ==
        daily_all[match(daily_model$feature_date, daily_all$date), wind_cols]),
  all(daily_model[, precip_cols] ==
        daily_all[match(daily_model$feature_date, daily_all$date), precip_cols])
)

# ============================================================
# 5. 写出 CSV（日期统一为 YYYY-MM-DD 字符串）
# ============================================================
daily_all_csv <- daily_all
daily_all_csv$date <- format(daily_all_csv$date, "%Y-%m-%d")
write.csv(daily_all_csv, file.path(DIR_PROCESSED, "daily_all.csv"), row.names = FALSE)

daily_model_out <- daily_model
daily_model_out$feature_date <- format(daily_model_out$feature_date, "%Y-%m-%d")
daily_model_out$target_date  <- format(daily_model_out$target_date,  "%Y-%m-%d")
write.csv(daily_model_out, file.path(DIR_PROCESSED, "daily_model.csv"), row.names = FALSE)

# 样本筛选计数表：各阶段样本数
sample_counts <- data.frame(
  stage = c(
    "原始小时记录数（原始 CSV 行数）",
    "日历日（daily_all.csv 行数）",
    "有效日（valid_hours >= 20）",
    "排除：特征日无效",
    "排除：目标日无效或无次日",
    "日表行数（daily_model.csv 行数）"
  ),
  n = c(nrow(raw), nrow(daily_all), sum(!is.na(daily_all$pm25)),
        n_excl_feature, n_excl_target, nrow(daily_model)),
  stringsAsFactors = FALSE
)
write.csv(sample_counts, file.path(DIR_TABLES, "sample_counts.csv"), row.names = FALSE)

# 分段阳性统计表：各段样本数、阳性数、阳性率（%）
pct <- function(x) round(x * 100, 2)
split_pos <- data.frame(
  split = c(split_levels, "total"),
  n = c(split_n, nrow(daily_model)),
  pos_60 = c(split_pos60, sum(daily_model$high_pm25_next)),
  rate_60_pct = c(pct(split_pos60 / split_n), pct(mean(daily_model$high_pm25_next))),
  pos_150 = c(split_pos150, sum(daily_model$high150_pm25_next)),
  rate_150_pct = c(pct(split_pos150 / split_n), pct(mean(daily_model$high150_pm25_next))),
  stringsAsFactors = FALSE
)
write.csv(split_pos, file.path(DIR_TABLES, "split_positives.csv"), row.names = FALSE)

# ============================================================
# 6. 控制台摘要
# ============================================================
cat("\n=== 01_prepare_daily.R 运行完成 ===\n")
cat("daily_all.csv（自然日汇总）：", nrow(daily_all), "行；有效日", sum(!is.na(daily_all$pm25)), "天\n")
cat("daily_model.csv（日表）：", nrow(daily_model), "行\n\n")
cat("样本筛选计数：\n")
print(sample_counts, row.names = FALSE)
cat("\n分段阳性统计：\n")
print(split_pos, row.names = FALSE)
cat("\n输出文件：\n")
cat(" -", file.path(DIR_PROCESSED, "daily_all.csv"), "\n")
cat(" -", file.path(DIR_PROCESSED, "daily_model.csv"), "\n")
cat(" -", file.path(DIR_TABLES, "sample_counts.csv"), "\n")
cat(" -", file.path(DIR_TABLES, "split_positives.csv"), "\n")
