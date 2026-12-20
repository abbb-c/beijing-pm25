# 05_evaluate.R
# 负责人：D
# 职责：全组唯一的指标计算处。只读预测文件，不重新训练，保证报告与 PPT 数字只有一个来源。
# 输入：outputs/predictions/reg_*.csv、outputs/predictions/clf_*.csv、docs/frozen.md
# 输出：outputs/tables/final_metrics.csv    三模型 × 三段的 MAE / RMSE / R² / AUC / PR-AUC
#       outputs/tables/final_gain.csv       M1→M2→M3 的增量（μg/m³、AUC、阈值下的概率差）
#       outputs/figures/eval_*.png          预测-实测对照、增益条形图
#
# 原则：任何写进报告的数字都必须能在 final_metrics.csv 或 final_gain.csv 里查到。
# 依赖：00_config.R、outputs/predictions/*
