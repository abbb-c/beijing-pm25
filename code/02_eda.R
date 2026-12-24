# 02_eda.R
# 职责：探索性可视化与描述统计。
# 输入：data/processed/daily_all.csv
#       data/processed/daily_model.csv
# 输出：outputs/figures/eda_*.png
#       outputs/tables/desc_*.csv
#       docs/eda_findings.md
#
# 计划产出的图：
#   eda_missing.png       每日有效小时数分布+ 按年 / 按月缺失率
#   eda_distribution.png  PM2.5 日均浓度分布
#   eda_trend.png         PM2.5 日均时间序列 + 30 天滚动均值
#   eda_month.png         按月份箱线图 + 各月 >60 比例
#   eda_season.png        按季节箱线图 + 各季节 >60 比例
#   eda_persistence.png   次日浓度 vs 当天浓度散点 + lag 1-7 自相关
#   eda_corr.png          pm25_today / pm25_next / month / TEMP / DEWP / PRES / Iws 相关矩阵热图
#   eda_weather_bins.png  按气温 / 露点 / 气压 / 风速四分位分组的 PM2.5 均值
#   eda_wind.png          按主导风向分组的 PM2.5 日均浓度
#   eda_precip.png        按降雨 / 降雪最大累计读数分组的 PM2.5 日均浓度
#
# 计划产出的表：
#   desc_missing_by_year.csv     按年：有效小时缺失率、无效日数
#   desc_missing_by_month.csv    按月：有效小时缺失率、无效日数
#   desc_hours_distribution.csv  每日有效小时数频数分布
#   desc_summary.csv             PM2.5 描述统计
#   desc_monthly.csv             各月样本数、均值、中位数、>60 / >150 比例
#   desc_season.csv              各季节样本数、均值、中位数、>60 / >150 比例
#   desc_persistence.csv         Pearson / Spearman 相关、lag 1-7 自相关
#   desc_corr.csv                Pearson 相关矩阵
#   desc_wind.csv                按主导风向分组的统计
#   desc_precip.csv              按降雨 / 降雪最大累计读数分组的统计
#
# 依赖：00_config.R、data/processed/daily_all.csv、data/processed/daily_model.csv

# ============================================================
# 0. 环境准备
# ============================================================
if (!exists("MIN_HOURS")) {
  source("code/00_config.R")
}

library(ggplot2)
library(scales)
library(gridExtra)

INPUT_DAILY_ALL   <- file.path(DIR_PROCESSED, "daily_all.csv")
INPUT_DAILY_MODEL <- file.path(DIR_PROCESSED, "daily_model.csv")

if (!file.exists(INPUT_DAILY_ALL) || !file.exists(INPUT_DAILY_MODEL)) {
  stop("找不到输入数据，请先运行 code/01_prepare_daily.R 生成 data/processed/ 下的 CSV")
}

dir.create(DIR_FIGURES, recursive = TRUE, showWarnings = FALSE)
dir.create(DIR_TABLES,  recursive = TRUE, showWarnings = FALSE)
dir.create("docs",      recursive = TRUE, showWarnings = FALSE)

# 中文字体：Windows 下注册 Microsoft YaHei，避免图内中文变方框
font_family <- "sans"
if (.Platform$OS.type == "windows") {
  windowsFonts(yahei = windowsFont("Microsoft YaHei"))
  font_family <- "yahei"
}

theme_set(
  theme_bw(base_family = font_family, base_size = 11) +
    theme(panel.grid.minor = element_blank(),
          plot.title = element_text(face = "bold", size = 12),
          legend.position = "bottom")
)

# 打开临时 PNG 设备：arrangeGrob 在无设备时会用默认 PostScript 设备测量文字，
# 找不到自定义中文字体而报警告；开着 png 设备即可正常测量
tmp_device_file <- tempfile(fileext = ".png")
png(tmp_device_file, width = 1000, height = 800)

# 统一出图函数
save_plot <- function(plot, filename, width = 9, height = 5.5, dpi = 150) {
  ggsave(
    filename = file.path(DIR_FIGURES, filename),
    plot = plot, width = width, height = height, dpi = dpi,
    bg = "white"
  )
}

# ============================================================
# 1. 读取数据与基本核对
# ============================================================
daily_all <- read.csv(INPUT_DAILY_ALL, stringsAsFactors = FALSE)
daily_all$date  <- as.Date(daily_all$date)
daily_all$year  <- as.integer(format(daily_all$date, "%Y"))
daily_all$month <- as.integer(format(daily_all$date, "%m"))

daily_model <- read.csv(INPUT_DAILY_MODEL, stringsAsFactors = FALSE)
daily_model$feature_date <- as.Date(daily_model$feature_date)
daily_model$target_date  <- as.Date(daily_model$target_date)

stopifnot(
  all(c("date", "valid_hours", "pm25", "TEMP", "DEWP", "PRES", "Iws",
        "wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share",
        "rain_acc_hours_max", "snow_acc_hours_max") %in% names(daily_all)),
  all(c("feature_date", "target_date", "split", "pm25_today", "pm25_next",
        "high_pm25_next", "high150_pm25_next", "month",
        "TEMP", "DEWP", "PRES", "Iws") %in% names(daily_model)),
  !anyNA(daily_all$date),
  !anyNA(daily_model$feature_date)
)

valid_pm <- daily_all[!is.na(daily_all$pm25), ]

# 选模相关 EDA 仅使用 2010–2013 训练+验证期，避免使用 2014 留出期次日浓度
daily_model_dev <- daily_model[daily_model$split != "test", ]
daily_all_dev   <- daily_all[daily_all$year <= 2013L, ]
valid_pm_dev    <- valid_pm[valid_pm$year <= 2013L, ]

# ============================================================
# 2. 数据质量与预处理
# ============================================================
# 每日有效小时数频数（0-24，缺失档位补 0）
hours_dist <- as.data.frame(table(factor(daily_all$valid_hours, levels = 0:24)))
names(hours_dist) <- c("valid_hours", "days")
hours_dist$valid_hours <- as.integer(as.character(hours_dist$valid_hours))
hours_dist$pct <- round(hours_dist$days / nrow(daily_all) * 100, 2)
write.csv(hours_dist, file.path(DIR_TABLES, "desc_hours_distribution.csv"), row.names = FALSE)

# 按年/按月缺失率：每个自然日应有24个小时槽位（表）
summarise_missing <- function(df, by) {
  key <- df[[by]]
  out <- data.frame(
    key         = sort(unique(key)),
    days        = as.integer(tapply(df$valid_hours, key, length)),
    valid_days  = as.integer(tapply(df$valid_hours, key, function(x) sum(x >= MIN_HOURS))),
    valid_hours = as.integer(tapply(df$valid_hours, key, sum))
  )
  out$invalid_days    <- out$days - out$valid_days
  out$possible_hours  <- out$days * 24L
  out$missing_rate_pct <- round((1 - out$valid_hours / out$possible_hours) * 100, 2)
  names(out)[1] <- by
  out
}

missing_year  <- summarise_missing(daily_all, "year")
missing_month <- summarise_missing(daily_all, "month")
write.csv(missing_year,  file.path(DIR_TABLES, "desc_missing_by_year.csv"),  row.names = FALSE)
write.csv(missing_month, file.path(DIR_TABLES, "desc_missing_by_month.csv"), row.names = FALSE)

# 有效小时数分档 + 缺失按年/按月（图）
# 把 0-24 小时合并成 4 档，避免 24 小时的长柱把不足门槛的天数压扁
g_drop <- paste0("< ", MIN_HOURS, " 小时（剔除）")
g_keep <- paste0(">= ", MIN_HOURS, " 小时（保留）")
hours_group <- data.frame(
  group = factor(
    c("0 小时", paste0("1-", MIN_HOURS - 1L, " 小时"),
      paste0(MIN_HOURS, "-23 小时"), "24 小时"),
    levels = c("0 小时", paste0("1-", MIN_HOURS - 1L, " 小时"),
               paste0(MIN_HOURS, "-23 小时"), "24 小时")
  ),
  days = c(
    sum(daily_all$valid_hours == 0L),
    sum(daily_all$valid_hours >= 1L & daily_all$valid_hours < MIN_HOURS),
    sum(daily_all$valid_hours >= MIN_HOURS & daily_all$valid_hours < 24L),
    sum(daily_all$valid_hours == 24L)
  )
)
hours_group$pct <- round(hours_group$days / nrow(daily_all) * 100, 2)
hours_group$status <- factor(rep(c(g_drop, g_keep), c(2L, 2L)),
                             levels = c(g_drop, g_keep))

p_hours <- ggplot(hours_group, aes(x = group, y = days, fill = status)) +
  geom_col(width = 0.65) +
  geom_text(aes(label = sprintf("%d 天（%.2f%%）", days, pct)),
            vjust = -0.4, size = 3.4) +
  scale_fill_manual(values = setNames(c("tomato", "steelblue"), c(g_drop, g_keep))) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
  labs(title = "(a) 每日有效 PM2.5 小时数分档", subtitle = paste0("门槛：", MIN_HOURS, " 小时"),
       x = "每日有效小时数", y = "天数", fill = NULL)

p_miss_year <- ggplot(missing_year, aes(x = factor(year), y = missing_rate_pct)) +
  geom_col(fill = "LIGHTBLUE", width = 0.6) +
  geom_text(aes(label = sprintf("%.2f%%", missing_rate_pct)), vjust = -0.4, size = 3.3) +
  labs(title = "(b) 按年份 PM2.5 缺失率", x = "年份", y = "缺失率（%）") +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15)))

p_miss_month <- ggplot(missing_month, aes(x = month, y = missing_rate_pct)) +
  geom_col(fill = "LIGHTBLUE", width = 0.7) +
  labs(title = "(c) 按月份 PM2.5 缺失率", x = "月份", y = "缺失率（%）") +
  scale_x_continuous(breaks = 1:12)

g_missing <- arrangeGrob(p_hours, p_miss_year, p_miss_month, ncol = 1, heights = c(1.1, 1, 1))
save_plot(g_missing, "eda_missing.png", width = 9, height = 11)

# 样本筛选计数（供结论汇总使用）
n_hours_raw   <- nrow(daily_all) * 24L
n_valid_days  <- sum(daily_all$valid_hours >= MIN_HOURS)
n_excl_feat   <- sum(daily_all$valid_hours < MIN_HOURS)
n_excl_target <- n_valid_days - nrow(daily_model)

# ============================================================
# 3. 浓度分布与阈值背景
# ============================================================
pm <- valid_pm_dev$pm25

desc_summary <- data.frame(
  metric = c("n_valid_days", "mean", "sd", "median", "q1", "q3", "iqr",
             "min", "max", "p90", "p95", "p99", "prop_gt_60_pct", "prop_gt_150_pct"),
  value = c(length(pm), mean(pm), sd(pm), median(pm),
            unname(quantile(pm, 0.25)), unname(quantile(pm, 0.75)), unname(IQR(pm)),
            min(pm), max(pm),
            unname(quantile(pm, 0.90)), unname(quantile(pm, 0.95)), unname(quantile(pm, 0.99)),
            mean(pm > TH_MAIN) * 100, mean(pm > TH_EXTRA) * 100),
  stringsAsFactors = FALSE
)
desc_summary$value <- round(desc_summary$value, 2)
write.csv(desc_summary, file.path(DIR_TABLES, "desc_summary.csv"), row.names = FALSE)

p_dist <- ggplot(valid_pm_dev, aes(x = pm25)) +
  geom_histogram(bins = 60, fill = "steelblue", colour = "white", linewidth = 0.2) +
  geom_vline(xintercept = TH_MAIN,  linetype = "dashed", colour = "firebrick", linewidth = 0.8) +
  geom_vline(xintercept = TH_EXTRA, linetype = "dashed", colour = "darkred", linewidth = 0.8) +
  geom_vline(xintercept = mean(pm),   linetype = "solid",  colour = "navy", linewidth = 0.8) +
  geom_vline(xintercept = median(pm), linetype = "dotdash", colour = "darkgreen", linewidth = 0.8) +
  annotate("text", x = TH_MAIN, y = Inf, label = paste0("阈值 ", TH_MAIN),
           vjust = 1.5, hjust = -0.05, colour = "firebrick", size = 3.4) +
  annotate("text", x = TH_EXTRA, y = Inf, label = paste0("阈值 ", TH_EXTRA),
           vjust = 1.5, hjust = -0.05, colour = "darkred", size = 3.4) +
  annotate("text", x = mean(pm), y = Inf, label = paste0("均值 ", round(mean(pm), 1)),
           vjust = 3.5, hjust = -0.05, colour = "navy", size = 3.4) +
  annotate("text", x = median(pm), y = Inf, label = paste0("中位数 ", round(median(pm), 1)),
           vjust = 5.0, hjust = -0.05, colour = "darkgreen", size = 3.4) +
  labs(title = "PM2.5 日均浓度分布（2010–2013 有效日）",
       subtitle = sprintf("n = %d；> %d 占 %.2f%%，> %d 占 %.2f%%",
                          length(pm), TH_MAIN, mean(pm > TH_MAIN) * 100,
                          TH_EXTRA, mean(pm > TH_EXTRA) * 100),
       x = "PM2.5 日均浓度（μg/m³）", y = "天数") +
  theme(plot.title = element_text(hjust = 0.5),
        plot.subtitle = element_text(hjust = 0.5))

save_plot(p_dist, "eda_distribution.png", width = 9, height = 5.5)

# ============================================================
# 4. 时间趋势与月份 / 季节分布
# ============================================================
# 月度统计（仅有效日）
monthly <- do.call(rbind, lapply(1:12, function(m) {
  d <- valid_pm_dev[valid_pm_dev$month == m, ]
  data.frame(
    month         = m,
    days          = nrow(d),
    mean          = mean(d$pm25),
    median        = median(d$pm25),
    sd            = sd(d$pm25),
    prop_gt60_pct = mean(d$pm25 > TH_MAIN) * 100,
    prop_gt150_pct = mean(d$pm25 > TH_EXTRA) * 100
  )
}))
num_cols <- c("mean", "median", "sd", "prop_gt60_pct", "prop_gt150_pct")
monthly[, num_cols] <- round(monthly[, num_cols], 2)
write.csv(monthly, file.path(DIR_TABLES, "desc_monthly.csv"), row.names = FALSE)

# 30 天滚动均值：窗口内至少 10 个有效日才计算（2010–2013）
roll_n <- 30L
roll_mean <- rep(NA_real_, nrow(daily_all_dev))
for (i in seq_len(nrow(daily_all_dev))) {
  idx  <- max(1L, i - roll_n + 1L):i
  vals <- daily_all_dev$pm25[idx]
  if (sum(!is.na(vals)) >= 10L) roll_mean[i] <- mean(vals, na.rm = TRUE)
}
daily_all_dev$roll30 <- roll_mean

p_trend <- ggplot(daily_all_dev, aes(x = date)) +
  geom_line(aes(y = pm25), colour = "grey70", linewidth = 0.3, na.rm = TRUE) +
  geom_line(aes(y = roll30), colour = "steelblue", linewidth = 1, na.rm = TRUE) +
  geom_vline(xintercept = as.Date("2013-01-01"), linetype = "dashed", colour = "grey30") +
  annotate("text", x = as.Date("2013-01-01"), y = Inf, label = "2013 验证",
           vjust = 1.5, hjust = -0.1, size = 3.2) +
  labs(title = "PM2.5 日均浓度时间趋势（30 天滚动均值，2010–2013）",
       x = "日期", y = "PM2.5 日均浓度（μg/m³）")+
  theme(plot.title = element_text(hjust = 0.5))

save_plot(p_trend, "eda_trend.png", width = 10, height = 5)

# 月份分布：箱线图 + 各月 >60 占比
valid_pm_dev$month_f <- factor(valid_pm_dev$month)

p_month_box <- ggplot(valid_pm_dev, aes(x = month_f, y = pm25)) +
  geom_boxplot(fill = "lightblue", colour = "steelblue4",
               outlier.size = 0.5, outlier.alpha = 0.5) +
  geom_hline(yintercept = TH_MAIN,  linetype = "dashed", colour = "firebrick") +
  geom_hline(yintercept = TH_EXTRA, linetype = "dashed", colour = "darkred") +
  labs(title = "(a) 各月 PM2.5 日均浓度分布（2010–2013）", x = "月份", y = "PM2.5 日均浓度（μg/m³）")+
  theme(plot.title = element_text(hjust = 0.5))

p_month_rate <- ggplot(monthly, aes(x = factor(month), y = prop_gt60_pct)) +
  geom_col(fill = "tomato", width = 0.7) +
  geom_text(aes(label = sprintf("%.1f", prop_gt60_pct)), vjust = -0.4, size = 3) +
  labs(title = "(b) 各月 > 60 μg/m³ 天数占比（2010–2013）", x = "月份", y = "占比（%）") +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15)))+
  theme(plot.title = element_text(hjust = 0.5))

g_month <- arrangeGrob(p_month_box, p_month_rate, ncol = 2, widths = c(1, 1))
save_plot(g_month, "eda_month.png", width = 11, height = 5)

# 季节聚合：春 3-5 月、夏 6-8 月、秋 9-11 月、冬 12-2 月
season_levels <- c("春季", "夏季", "秋季", "冬季")
valid_pm_dev$season <- factor(
  ifelse(valid_pm_dev$month %in% c(3, 4, 5), "春季",
         ifelse(valid_pm_dev$month %in% c(6, 7, 8), "夏季",
                ifelse(valid_pm_dev$month %in% c(9, 10, 11), "秋季", "冬季"))),
  levels = season_levels
)

seasonly <- do.call(rbind, lapply(season_levels, function(s) {
  d <- valid_pm_dev[valid_pm_dev$season == s, ]
  data.frame(
    season         = factor(s, levels = season_levels),
    days           = nrow(d),
    mean           = mean(d$pm25),
    median         = median(d$pm25),
    sd             = sd(d$pm25),
    prop_gt60_pct  = mean(d$pm25 > TH_MAIN) * 100,
    prop_gt150_pct = mean(d$pm25 > TH_EXTRA) * 100
  )
}))
seasonly[, num_cols] <- round(seasonly[, num_cols], 2)
write.csv(seasonly, file.path(DIR_TABLES, "desc_season.csv"), row.names = FALSE)

p_season_box <- ggplot(valid_pm_dev, aes(x = season, y = pm25)) +
  geom_boxplot(fill = "lightblue", colour = "steelblue4",
               outlier.size = 0.5, outlier.alpha = 0.5) +
  geom_hline(yintercept = TH_MAIN,  linetype = "dashed", colour = "firebrick") +
  geom_hline(yintercept = TH_EXTRA, linetype = "dashed", colour = "darkred") +
  labs(title = "(a) 各季节 PM2.5 日均浓度分布（2010–2013）", x = "季节", y = "PM2.5 日均浓度（μg/m³）") +
  theme(plot.title = element_text(hjust = 0.5))

p_season_rate <- ggplot(seasonly, aes(x = season, y = prop_gt60_pct)) +
  geom_col(fill = "tomato", width = 0.6) +
  geom_text(aes(label = sprintf("%.1f", prop_gt60_pct)), vjust = -0.4, size = 3) +
  labs(title = "(b) 各季节 > 60 μg/m³ 天数占比（2010–2013）", x = "季节", y = "占比（%）") +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
  theme(plot.title = element_text(hjust = 0.5))

g_season <- arrangeGrob(p_season_box, p_season_rate, ncol = 2, widths = c(1, 1))
save_plot(g_season, "eda_season.png", width = 10, height = 5)

# ============================================================
# 5. 持续性：次日浓度 vs 当天浓度（2010–2013 训练+验证）
# ============================================================
pearson_r  <- cor(daily_model_dev$pm25_today, daily_model_dev$pm25_next, use = "complete.obs")
spearman_r <- cor(daily_model_dev$pm25_today, daily_model_dev$pm25_next,
                  method = "spearman", use = "complete.obs")

# 日表序列的 lag 1-7 自相关（2010–2013，按日历日对齐，成对完整观测）
pm_series <- daily_all_dev$pm25
lag_acf <- sapply(1:7, function(k) {
  cor(pm_series[seq_len(length(pm_series) - k)],
      pm_series[(1 + k):length(pm_series)],
      use = "complete.obs")
})

desc_persistence <- data.frame(
  metric = c("pearson_r_today_next", "spearman_r_today_next", paste0("acf_lag", 1:7)),
  value  = round(c(pearson_r, spearman_r, lag_acf), 4),
  stringsAsFactors = FALSE
)
write.csv(desc_persistence, file.path(DIR_TABLES, "desc_persistence.csv"), row.names = FALSE)

p_scatter <- ggplot(daily_model_dev, aes(x = pm25_today, y = pm25_next)) +
  geom_point(aes(colour = split), alpha = 0.45, size = 1.1) +
  geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = "black") +
  geom_hline(yintercept = TH_MAIN, linetype = "dotted", colour = "firebrick") +
  geom_vline(xintercept = TH_MAIN, linetype = "dotted", colour = "firebrick") +
  annotate("text", x = Inf, y = Inf,
           label = sprintf("Pearson r = %.3f\nSpearman ρ = %.3f", pearson_r, spearman_r),
           hjust = 1.1, vjust = 1.3, size = 3.5) +
  labs(title = "(a) 次日浓度 vs 当天浓度（2010–2013）",
       x = "当天 PM2.5（μg/m³）", y = "次日 PM2.5（μg/m³）")+
  theme(plot.title = element_text(hjust = 0.5))

acf_df <- data.frame(lag = 1:7, acf = as.numeric(lag_acf))
p_acf <- ggplot(acf_df, aes(x = factor(lag), y = acf)) +
  geom_col(fill = "steelblue", width = 0.6) +
  geom_hline(yintercept = 0, colour = "grey30") +
  geom_text(aes(label = sprintf("%.2f", acf)), vjust = -0.4, size = 3) +
  labs(title = "(b) 日浓度自相关（2010–2013）", x = "滞后天数", y = "自相关系数") +
  scale_y_continuous(limits = c(min(0, min(lag_acf) - 0.05), 1.05),
                     expand = expansion(mult = c(0, 0.02)))+
  theme(plot.title = element_text(hjust = 0.5))

g_persist <- arrangeGrob(p_scatter, p_acf, ncol = 2, widths = c(2, 1))
save_plot(g_persist, "eda_persistence.png", width = 11, height = 5)

# ============================================================
# 6. 气象变量
# ============================================================
# pm2.5+month+连续气象变量相关性（2010–2013 训练+验证；降雨和降雪分析见后）
corr_vars <- c("pm25_today", "pm25_next", "month", "TEMP", "DEWP", "PRES", "Iws")
corr_mat <- cor(daily_model_dev[, corr_vars], use = "pairwise.complete.obs")

corr_out <- data.frame(variable = rownames(corr_mat), round(corr_mat, 4),
                       row.names = NULL, check.names = FALSE)
write.csv(corr_out, file.path(DIR_TABLES, "desc_corr.csv"), row.names = FALSE)

corr_long <- data.frame(
  var1 = rep(rownames(corr_mat), times = ncol(corr_mat)),
  var2 = rep(colnames(corr_mat), each = nrow(corr_mat)),
  corr = as.vector(corr_mat)
)
corr_long$var1 <- factor(corr_long$var1, levels = corr_vars)
corr_long$var2 <- factor(corr_long$var2, levels = rev(corr_vars))

p_corr <- ggplot(corr_long, aes(x = var2, y = var1, fill = corr)) +
  geom_tile(colour = "white", linewidth = 0.5) +
  geom_text(aes(label = sprintf("%.2f", corr)), size = 3.2) +
  scale_fill_gradient2(low = "steelblue", mid = "white", high = "firebrick",
                       midpoint = 0, limits = c(-1, 1)) +
  labs(title = "变量相关矩阵（Pearson，2010–2013）", x = NULL, y = NULL, fill = "r") +
  coord_fixed() +
  theme(legend.position = "right",
        axis.text.x = element_text(angle = 45, hjust = 1),
        plot.title = element_text(hjust = 0.5))

save_plot(p_corr, "eda_corr.png", width = 8, height = 6.5)

# 连续气象变量四分位分组
weather_vars <- c("TEMP", "DEWP", "PRES", "Iws")
bin_tables <- list()
bin_plots <- lapply(weather_vars, function(v) {
  x   <- daily_model_dev[[v]]
  br  <- unique(quantile(x, probs = seq(0, 1, 0.25), na.rm = TRUE))
  grp <- cut(x, breaks = br, include.lowest = TRUE)
  d   <- aggregate(daily_model_dev$pm25_today, by = list(bin = grp), FUN = mean, na.rm = TRUE)
  names(d) <- c("bin", "mean_pm25")
  d$n <- as.integer(table(grp))
  d$var <- v
  bin_tables[[v]] <<- d
  ggplot(d, aes(x = bin, y = mean_pm25)) +
    geom_col(fill = "steelblue", width = 0.55) +
    geom_text(aes(label = sprintf("%.1f", mean_pm25)), vjust = -0.4, size = 3) +
    labs(title = paste0(v, " 四分位分组（2010–2013）"), x = paste0(v, " 分组"), y = "PM2.5 均值") +
    scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
    theme(axis.text.x = element_text(size = 7.5),
    plot.title = element_text(hjust = 0.5),
      plot.subtitle = element_text(hjust = 0.5))
})

g_bins <- arrangeGrob(grobs = bin_plots, ncol = 2)
save_plot(g_bins, "eda_weather_bins.png", width = 11, height = 7.5)

# 风向组成：按主导风向分组（并列时取顺序靠前者）
wind_labels <- c("NW", "NE", "SE", "cv")
wind_mat <- as.matrix(valid_pm_dev[, c("wind_nw_share", "wind_ne_share",
                                       "wind_se_share", "wind_cv_share")])
valid_pm_dev$dominant_wind <- factor(
  wind_labels[max.col(wind_mat, ties.method = "first")],
  levels = wind_labels
)

wind_summary <- do.call(rbind, lapply(wind_labels, function(g) {
  d <- valid_pm_dev[valid_pm_dev$dominant_wind == g, ]
  data.frame(
    dominant_wind  = g,
    days           = nrow(d),
    mean           = mean(d$pm25),
    median         = median(d$pm25),
    prop_gt60_pct  = mean(d$pm25 > TH_MAIN) * 100,
    prop_gt150_pct = mean(d$pm25 > TH_EXTRA) * 100
  )
}))
wind_summary[, c("mean", "median", "prop_gt60_pct", "prop_gt150_pct")] <-
  round(wind_summary[, c("mean", "median", "prop_gt60_pct", "prop_gt150_pct")], 2)
write.csv(wind_summary, file.path(DIR_TABLES, "desc_wind.csv"), row.names = FALSE)

p_wind <- ggplot(valid_pm_dev, aes(x = dominant_wind, y = pm25)) +
  geom_boxplot(fill = "lightblue", colour = "steelblue4",
               outlier.size = 0.5, outlier.alpha = 0.5) +
  geom_hline(yintercept = TH_MAIN,  linetype = "dashed", colour = "firebrick") +
  geom_hline(yintercept = TH_EXTRA, linetype = "dashed", colour = "darkred") +
  labs(title = "按主导风向分组的 PM2.5 日均浓度（2010–2013）", x = "主导风向",
       y = "PM2.5 日均浓度（μg/m³）") +
  theme(plot.title = element_text(hjust = 0.5))

save_plot(p_wind, "eda_wind.png", width = 6.5, height = 5)

# 降水最大累计读数：按日表 rain_acc_hours_max / snow_acc_hours_max 分档
precip_breaks <- c(-Inf, 0, 2, 5, Inf)
precip_labels <- c("0", "1-2", "3-5", ">5")
valid_pm_dev$rain_bin <- cut(valid_pm_dev$rain_acc_hours_max,
                             breaks = precip_breaks, labels = precip_labels)
valid_pm_dev$snow_bin <- cut(valid_pm_dev$snow_acc_hours_max,
                             breaks = precip_breaks, labels = precip_labels)

summarise_precip <- function(bin, variable) {
  do.call(rbind, lapply(levels(bin), function(g) {
    d <- valid_pm_dev[bin == g, ]
    data.frame(
      variable       = variable,
      group          = factor(g, levels = levels(bin)),
      days           = nrow(d),
      mean           = mean(d$pm25),
      median         = median(d$pm25),
      prop_gt60_pct  = mean(d$pm25 > TH_MAIN) * 100,
      prop_gt150_pct = mean(d$pm25 > TH_EXTRA) * 100
    )
  }))
}
precip_summary <- rbind(
  summarise_precip(valid_pm_dev$rain_bin, "降雨最大累计读数"),
  summarise_precip(valid_pm_dev$snow_bin, "降雪最大累计读数")
)
precip_summary[, c("mean", "median", "prop_gt60_pct", "prop_gt150_pct")] <-
  round(precip_summary[, c("mean", "median", "prop_gt60_pct", "prop_gt150_pct")], 2)
write.csv(precip_summary, file.path(DIR_TABLES, "desc_precip.csv"), row.names = FALSE)

rain_sum <- precip_summary[precip_summary$variable == "降雨最大累计读数", ]
snow_sum <- precip_summary[precip_summary$variable == "降雪最大累计读数", ]

p_rain <- ggplot(rain_sum, aes(x = group, y = mean)) +
  geom_col(fill = "steelblue", width = 0.65) +
  geom_text(aes(label = sprintf("%.1f", mean)), vjust = -0.4, size = 3) +
  labs(title = "(a) 降雨最大累计读数分组（2010–2013）", x = "rain_acc_hours_max（h）",
       y = "当天 PM2.5 均值（μg/m³）",
       subtitle = paste0("各组天数：", paste(rain_sum$days, collapse = " / "))) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
  theme(plot.title = element_text(hjust = 0.5),
        plot.subtitle = element_text(hjust = 0.5))

p_snow <- ggplot(snow_sum, aes(x = group, y = mean)) +
  geom_col(fill = "steelblue", width = 0.65) +
  geom_text(aes(label = sprintf("%.1f", mean)), vjust = -0.4, size = 3) +
  labs(title = "(b) 降雪最大累计读数分组（2010–2013）", x = "snow_acc_hours_max（h）",
       y = "当天 PM2.5 均值（μg/m³）",
       subtitle = paste0("各组天数：", paste(snow_sum$days, collapse = " / "))) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
  theme(plot.title = element_text(hjust = 0.5),
        plot.subtitle = element_text(hjust = 0.5))

g_precip <- arrangeGrob(p_rain, p_snow, ncol = 2)
save_plot(g_precip, "eda_precip.png", width = 10, height = 5)

# ============================================================
# 7. 结论汇总 docs/eda_findings.md
# ============================================================
fmt <- function(x, d = 2) formatC(x, format = "f", digits = d)

peak_month <- monthly[which.max(monthly$mean), ]
low_month  <- monthly[which.min(monthly$mean), ]
peak_rate  <- monthly[which.max(monthly$prop_gt60_pct), ]
low_rate   <- monthly[which.min(monthly$prop_gt60_pct), ]
peak_season_mean <- seasonly[which.max(seasonly$mean), ]
low_season_mean  <- seasonly[which.min(seasonly$mean), ]
peak_season_rate <- seasonly[which.max(seasonly$prop_gt60_pct), ]
low_season_rate  <- seasonly[which.min(seasonly$prop_gt60_pct), ]

peak_roll_i <- which.max(daily_all_dev$roll30)
peak_roll_date <- daily_all_dev$date[peak_roll_i]
peak_roll_val  <- daily_all_dev$roll30[peak_roll_i]

weather_cor <- corr_mat[c("TEMP", "DEWP", "PRES", "Iws"), "pm25_today"]
strong_cor_var <- names(which.max(abs(weather_cor)))
weak_cor_var <- names(which.min(abs(weather_cor)))
weather_cor_note <- if (max(abs(weather_cor)) < 0.3) {
  "单变量线性相关整体偏弱"
} else {
  "单变量线性相关不可忽略"
}
weather_pairs <- combn(c("TEMP", "DEWP", "PRES", "Iws"), 2)
weather_pair_r <- apply(weather_pairs, 2, function(p) corr_mat[p[1], p[2]])
strong_idx <- which(abs(weather_pair_r) >= 0.7)
strong_idx <- strong_idx[order(-abs(weather_pair_r[strong_idx]))]
strong_pairs_text <- if (length(strong_idx)) {
  paste(sprintf("%s-%s r = %s", weather_pairs[1, strong_idx], weather_pairs[2, strong_idx],
                fmt(weather_pair_r[strong_idx], 2)), collapse = "，")
} else {
  "无 |r| ≥ 0.7 的气象变量对"
}

peak_wind <- wind_summary[which.max(wind_summary$mean), ]
low_wind  <- wind_summary[which.min(wind_summary$mean), ]

# 气象四分位分组走势（单调上升 / 单调下降 / 非单调）
bin_seq <- function(v) paste(fmt(bin_tables[[v]]$mean_pm25, 1), collapse = " → ")
bin_shape <- function(x) {
  if (all(diff(x) >= 0)) "单调上升" else if (all(diff(x) <= 0)) "单调下降" else "非单调"
}
bin_lines <- vapply(weather_vars, function(v) {
  sprintf("- %s 四分位组的 PM2.5 均值依次为 %s μg/m³（%s）。",
          v, bin_seq(v), bin_shape(bin_tables[[v]]$mean_pm25))
}, character(1))

findings <- c(
  "# EDA 结论汇总",
  "",
  "> 由 `code/02_eda.R` 自动生成；所有数字来自 `data/processed/daily_all.csv` 与 `daily_model.csv` 的实测计算。",
  "",
  "> 范围说明：第 1–2 节为全期（2010–2014）数据质量与样本筛选；第 3–8 节均仅使用 2010–2013（训练+验证）数据，不使用 2014 留出期。",
  "",
  "## 1. 数据质量（`eda_missing.png`）",
  sprintf("- 全期（2010–2014）按年缺失率：%s。",
          paste(sprintf("%d 年 %s%%", missing_year$year, fmt(missing_year$missing_rate_pct)), collapse = "，")),
  sprintf("- 全期共 %d 天有效小时数不足 %d 小时被剔除。", n_excl_feat, MIN_HOURS),
  "",
  "## 2. 样本筛选",
  sprintf("- 全期筛选：原始小时记录 %s 小时 → 日历日 %d 天 → 有效日 %d 天（排除 %d）→ 日表 %d 条（排除 %d）。",
          format(n_hours_raw, big.mark = ","),  nrow(daily_all),
          n_valid_days, n_excl_feat, nrow(daily_model), n_excl_target),
  "",
  "## 3. 浓度分布（`eda_distribution.png`，2010–2013）",
  sprintf("- 2010–2013 有效日 PM2.5 均值 %s、中位数 %s、最大值 %s μg/m³；> %d 占 %s%%，> %d 占 %s%%。",
          fmt(mean(pm), 1), fmt(median(pm), 1), fmt(max(pm), 0),
          TH_MAIN, fmt(mean(pm > TH_MAIN) * 100), TH_EXTRA, fmt(mean(pm > TH_EXTRA) * 100)),
  sprintf("- 以上按 2010–2013（训练+验证）全部 %d 个有效日统计；同范围日表（%d 条）的 >60 占比为 %s%%。",
          length(pm), nrow(daily_model_dev), fmt(mean(daily_model_dev$high_pm25_next) * 100)),
  "",
  "## 4. 时间趋势（`eda_trend.png`，2010–2013）",
  sprintf("- 2010–2013（训练+验证）30 天滚动均值最高点出现在 %s，约为 %s μg/m³。",
          format(peak_roll_date, "%Y-%m-%d"), fmt(peak_roll_val, 1)),
  "",
  "## 5. 月份分布（`eda_month.png`，2010–2013）",
  sprintf("- 月均浓度最高为 %d 月（%s μg/m³），最低为 %d 月（%s μg/m³）。",
          peak_month$month, fmt(peak_month$mean, 1), low_month$month, fmt(low_month$mean, 1)),
  sprintf("- 超过 %d μg/m³ 占比最高的月份是 %d 月（%s%%），最低的是 %d 月（%s%%）；各月均在 %s%% 以上。",
          TH_MAIN, peak_rate$month, fmt(peak_rate$prop_gt60_pct),
          low_rate$month, fmt(low_rate$prop_gt60_pct), fmt(min(monthly$prop_gt60_pct))),
  "",
  "## 6. 季节聚合（`eda_season.png`，2010–2013）",
  sprintf("- 按春（3-5 月）/ 夏（6-8 月）/ 秋（9-11 月）/ 冬（12-2 月）聚合，季均浓度最高的是%s（%s μg/m³），最低的是%s（%s μg/m³）。",
          peak_season_mean$season, fmt(peak_season_mean$mean, 1),
          low_season_mean$season, fmt(low_season_mean$mean, 1)),
  sprintf("- 超过 %d μg/m³ 占比最高的季节是%s（%s%%），最低的是%s（%s%%）。",
          TH_MAIN, peak_season_rate$season, fmt(peak_season_rate$prop_gt60_pct),
          low_season_rate$season, fmt(low_season_rate$prop_gt60_pct)),
  "",
  "## 7. 持续性（`eda_persistence.png`）",
  sprintf("- 2010–2013（训练+验证，n = %d）当天与次日浓度 Pearson r = %s（与 2010–2013 日序列 lag 1 自相关相同），Spearman ρ = %s；lag 2 降至 %s，lag 7 为 %s。",
          nrow(daily_model_dev), fmt(pearson_r, 3), fmt(spearman_r, 3),
          fmt(lag_acf[2], 3), fmt(lag_acf[7], 3)),
  "",
  "## 8. 气象变量（2010–2013 训练+验证）",
  "### 8.1 连续气象变量相关性（`eda_corr.png`）",
  sprintf("- 以下相关仅使用 2010–2013（训练+验证，n = %d）日表，不含 2014 留出期。",
          nrow(daily_model_dev)),
  sprintf("- 与当天 PM2.5 线性相关绝对值最大的气象变量是 %s（r = %s），最小的是 %s（r = %s），%s。",
          strong_cor_var, fmt(weather_cor[strong_cor_var], 2),
          weak_cor_var, fmt(weather_cor[weak_cor_var], 2), weather_cor_note),
  sprintf("- 气象变量间强相关（|r| ≥ 0.7）：%s；回归解读需结合 VIF。",
          strong_pairs_text),
  "",
  "### 8.2 连续气象变量四分位分组（`eda_weather_bins.png`）",
  bin_lines,
  "",
  "### 8.3 风向分组（`eda_wind.png`）",
  sprintf("- 按当天主导风向分组（取占比最高的风向），PM2.5 均值最高的是 %s（%s μg/m³），最低的是 %s（%s μg/m³）。",
          peak_wind$dominant_wind, fmt(peak_wind$mean, 1),
          low_wind$dominant_wind, fmt(low_wind$mean, 1)),
  "",
  "### 8.4 降水最大累计读数分组（`eda_precip.png`）",
  sprintf("- 降雨 `rain_acc_hours_max` 按 0 / 1-2 / 3-5 / >5 h 分组的当天 PM2.5 均值依次为 %s μg/m³。",
          paste(fmt(rain_sum$mean, 1), collapse = " → ")),
  sprintf("- 降雪 `snow_acc_hours_max` 同口径分组的当天 PM2.5 均值依次为 %s μg/m³。",
          paste(fmt(snow_sum$mean, 1), collapse = " → ")),
  "- 注意：`Ir` / `Is` 为累计读数，此处按日表中的最大累计读数分档，不代表当天实际降雨 / 降雪小时数。",
  "",
  "## 表清单",
  "- `desc_hours_distribution.csv`：每日有效小时数频数分布",
  "- `desc_missing_by_year.csv`：按年缺失率与无效日数",
  "- `desc_missing_by_month.csv`：按月缺失率与无效日数",
  "- `desc_summary.csv`：2010–2013 训练+验证期 PM2.5 描述统计",
  "- `desc_monthly.csv`：2010–2013 训练+验证期各月样本数、均值、中位数、>60 / >150 占比",
  "- `desc_season.csv`：2010–2013 训练+验证期各季节样本数、均值、中位数、>60 / >150 占比",
  "- `desc_persistence.csv`：2010–2013 训练+验证期的 Pearson / Spearman 相关与 lag 1-7 自相关",
  "- `desc_corr.csv`：2010–2013 训练+验证期的 Pearson 相关矩阵",
  "- `desc_wind.csv`：2010–2013 训练+验证期按主导风向分组的统计",
  "- `desc_precip.csv`：2010–2013 训练+验证期按降雨 / 降雪最大累计读数分组的统计"
)

con <- file(file.path("docs", "eda_findings.md"), open = "w", encoding = "UTF-8")
writeLines(findings, con)
close(con)

# ============================================================
# 8. 控制台摘要
# ============================================================
cat("\n=== 02_eda.R 运行完成 ===\n")
cat("图：", length(list.files(DIR_FIGURES, pattern = "^eda_.*\\.png$")), "张（outputs/figures/eda_*.png）\n")
cat("表：", length(list.files(DIR_TABLES,  pattern = "^desc_.*\\.csv$")), "张（outputs/tables/desc_*.csv）\n")
cat("结论：docs/eda_findings.md\n\n")
cat("按年缺失：\n"); print(missing_year, row.names = FALSE)
cat("\nPM2.5 描述统计：\n"); print(desc_summary, row.names = FALSE)

# 关闭临时测量设备并清理
dev.off()
unlink(tmp_device_file)
