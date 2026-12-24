# 职责：全组唯一的参数定义处。任何脚本都不得自行重复定义这些值。
# 依赖：无

# ---- 数据清洗 ----
MIN_HOURS <- 20        # 计算日均所需的最少有效小时数
RAW_FILE  <- "data/raw/PRSA_data_2010.1.1-2014.12.31.csv"

# ---- 分类阈值（μg/m³，日均口径）----
TH_MAIN  <- 60         # 主阈值：GB 3095—2026 过渡阶段 PM2.5 日均二级限值
TH_EXTRA <- 150        # 敏感性阈值：重污染口径

# ---- 时间划分（按 target_date 的年份）----
SPLIT_TRAIN <- 2010:2012
SPLIT_VALID <- 2013
SPLIT_TEST  <- 2014

# ---- 特征集 ----
FEAT_BASE <- c("pm25_today", "month")        # M2：当天浓度 + 月份（建模时按分类变量处理）
FEAT_WX   <- c("TEMP", "DEWP", "PRES", "Iws") # M3 追加的气象变量（当天逐小时日均）
FEAT_WIND <- c("wind_nw_share", "wind_ne_share", "wind_se_share", "wind_cv_share")
FEAT_RAIN <- "rain_acc_hours_max"            # 当天 Ir 最大累计读数
FEAT_SNOW <- "snow_acc_hours_max"            # 当天 Is 最大累计读数

# ---- Shiny 回放 ----
REPLAY_REG_MODEL <- "M8"  # 优先使用的回归候选
REPLAY_REG_FALLBACK <- "M7"  # M8 尚未交付到预测文件时沿用 M7
REPLAY_CLF_MODEL <- "C2"  # 次日 PM2.5 > TH_MAIN 的分类模型

# ---- 路径 ----
DIR_PROCESSED   <- "data/processed"
DIR_FIGURES     <- "outputs/figures"
DIR_TABLES      <- "outputs/tables"
DIR_MODELS      <- "outputs/models"
DIR_PREDICTIONS <- "outputs/predictions"
DIR_LOGS        <- "outputs/logs"
