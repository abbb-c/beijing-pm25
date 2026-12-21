# 02_eda.R
# 负责人：A
# 职责：探索性可视化。只读数据表，不改数据、不建模，产出图表与一句结论。
# 输入：data/processed/daily_all.csv（自然日汇总表，全部 1,826 天，有效小时不足的日期 pm25 为 NA）
#       data/processed/daily_model.csv（issue #1 日表，仅图 5 使用：pm25_today vs pm25_next）
# 输出：outputs/figures/*.png、outputs/tables/desc_*.csv
#
# 计划产出的主图（每张必须配一句由实测结果得出的结论）：
#   图 1  有效小时数分布 + 缺失按年/按月分布（说明 2010-2012 缺失偏高）
#   图 2  PM2.5 日均浓度时间趋势（按月均值 + 季节标记）
#   图 3  季节分布（按月份箱线图，标注 60 / 150 参考线）
#   图 4  气象变量与 PM2.5 的相关矩阵
#   图 5  次日浓度 vs 当天浓度散点（读 daily_model.csv，体现持续性与基线误差水平）
# 依赖：00_config.R、data/processed/daily_all.csv、data/processed/daily_model.csv
