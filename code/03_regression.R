# 03_regression.R
# 负责人：B
# 职责：回归建模与诊断。默认只输出 train/validation 结果，测试集需方案冻结后单独运行。
# 输入：data/processed/daily_model.csv（issue #1 日表）
# 输出：outputs/models/reg_*.rds
#       outputs/predictions/reg_*.csv   列：model, split, target_date, y_true, y_pred
#       outputs/tables/reg_compare.csv  MAE / RMSE / R²
#       outputs/figures/reg_resid_*.png 残差与拟合值、ACF
#
# 三个模型：
#   M1  朴素基线：y_pred = pm25_today
#   M2  log(y) ~ pm25_today + 月份哑变量
#   M3  log(y) ~ pm25_today + 月份哑变量 + TEMP + DEWP + PRES + Iws
#
# 诊断必须包含：VIF、残差 vs 拟合值、残差 ACF、Cook 距离、系数 95% 区间
# 依赖：00_config.R、data/processed/daily_model.csv
