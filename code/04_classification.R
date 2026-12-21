# 04_classification.R
# 负责人：C
# 职责：分类建模与报警阈值选择。默认只输出 train/validation 结果，测试集需方案冻结后单独运行。
# 输入：data/processed/daily_model.csv（issue #1 日表）
# 输出：outputs/models/clf_*.rds
#       outputs/predictions/clf_*.csv   列：model, split, target_date, y_true, y_prob
#       outputs/tables/clf_threshold.csv 各候选阈值下的 precision / recall / F1 / 误报数
#       outputs/figures/clf_roc_pr.png、clf_calibration.png
#
# 模型：
#   C1  logit(high_pm25_next)   ~ pm25_today + 月份           （基准）
#   C2  logit(high_pm25_next)   ~ pm25_today + 月份 + 气象     （主模型）
#   C3  logit(high150_pm25_next) ~ pm25_today + 月份 + 气象    （敏感性：重污染口径）
#
# 阈值规则：只在 validation 集上选，按 F1 最大；并列时取召回率更高者；选定后锁定并在 frozen.md 记录。
# 注意：主阈值 60 下阳性率约 63%，属高基线率，报告须同时给出 lift 与误报数，不用 accuracy。
# 依赖：00_config.R、data/processed/daily_model.csv
