# run_all.R
# 负责人：D
# 职责：一键复现。从仓库根目录执行：Rscript code/run_all.R
# 顺序：00 -> 01 -> 02 -> 03 -> 04 -> 05
# 注意：测试集相关步骤仅在 docs/frozen.md 已记录方案后才执行。

source("code/00_config.R")
source("code/01_prepare_daily.R")
source("code/02_eda.R")
source("code/03_regression.R")
run_regression()
source("code/04_classification.R")
source("code/05_evaluate.R")

# TODO: 串联各步骤，并在 outputs/logs/ 记录运行时间、R 版本与样本计数
