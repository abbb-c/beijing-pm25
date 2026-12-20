# 01_prepare_daily.R
# 负责人：A
# 职责：原始小时表 -> 日表 -> 配对建模表。这是全组唯一的数据接口。
# 输入：data/raw/PRSA_data_2010.1.1-2014.12.31.csv
# 输出：data/processed/daily.csv     —— 每个自然日一行：n_valid, pm25, TEMP, DEWP, PRES, Iws
#       data/processed/modeling.csv  —— 已配对、已划分，下游只读此文件
#
# modeling.csv 列契约（固定，不得增删）：
#   feature_date  特征日 t
#   target_date   目标日 t+1（必须恰好晚一天）
#   split         train / valid / test（按 target_date 年份）
#   y_reg         目标日 PM2.5 日均浓度
#   y_cls60       目标日是否 > 60
#   y_cls150      目标日是否 > 150
#   pm25_t        特征日 PM2.5 日均浓度
#   month         特征日月份（1-12）
#   TEMP, DEWP, PRES, Iws  特征日日均气象
#
# 规则：特征日与目标日都必须满足 n_valid >= MIN_HOURS，否则该样本整体剔除。
# 依赖：00_config.R

# TODO: 实现聚合、配对、划分，并输出一页样本计数（1826 天 -> 日表 -> 配对 -> 三段）
