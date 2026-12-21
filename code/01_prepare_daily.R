# 01_prepare_daily.R
# 负责人：A
# 职责：原始小时表 -> 日表 -> 配对建模表。这是全组唯一的数据接口。
# 输入：data/raw/PRSA_data_2010.1.1-2014.12.31.csv
# 输出：data/processed/daily.csv     —— 每个自然日一行（保留全部 1,826 天）
#       data/processed/modeling.csv  —— 已配对、已划分，下游只读此文件
#
# daily.csv 列说明：
#   date         自然日（YYYY-MM-DD）
#   valid_hours  当日有效 pm2.5 小时数
#   pm25         当日 PM2.5 日均浓度；valid_hours < MIN_HOURS 时为 NA（保留该行，供 EDA 统计缺失）
#   TEMP, DEWP, PRES, Iws  当日逐小时气象的日均值（原始气象无缺失）
#
# modeling.csv 列契约（字段名按 issue #1；固定，不得增删）：
#   feature_date        当天特征日期 t（YYYY-MM-DD）
#   target_date         预测对象日期 t+1（必须恰好晚一天）
#   split               按 target_date 年份：train(2010-2012) / validation(2013) / test(2014)
#   pm25_today          当天 PM2.5 日均浓度
#   valid_hours_today   当天有效 pm2.5 小时数
#   valid_hours_target  目标日有效 pm2.5 小时数（质检用，不得进特征）
#   pm25_next           目标日 PM2.5 日均浓度
#   high_pm25_next      目标日是否 > TH_MAIN（60）：1 / 0
#   high150_pm25_next   目标日是否 > TH_EXTRA（150）：1 / 0（C3 敏感性口径）
#   month               当天月份（1-12，建模时按分类变量处理）
#   TEMP, DEWP, PRES, Iws  当天逐小时气象的日均值（预测时已知）
#
# 规则：特征日与目标日都必须满足 valid_hours >= MIN_HOURS（20），否则该样本整体剔除；
#       目标日缺失/无效时不得跨天配对。
#       实测样本计数：日历日 1826 -> 日表有效 1711 -> 严格配对 1664
#       （特征日无效排除 115，目标日无效或无次日排除 47）
#       按 target_date 划分：train 957 / validation 357 / test 350
# 依赖：00_config.R

# TODO: 实现聚合、配对、划分，并输出样本计数表（outputs/tables/sample_counts.csv）
