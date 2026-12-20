# app.R
# 负责人：D
# 职责：原型系统（Shiny）。只读 outputs/ 下的预测文件，不重新训练模型，
#       保证答辩现场不因环境差异或重新拟合而出现与报告不一致的数字。
# 输入：outputs/predictions/*.csv、outputs/tables/final_metrics.csv
# 启动：Rscript -e "shiny::runApp('code/app')"
#
# 核心页面（历史回放）：
#   选择日期 -> 展示当天可用输入（浓度、月份、气象）
#            -> 展示预测浓度与预警概率
#            -> 展示事后观测值与是否命中
#            -> 展示历史基准率，提示预警可信度（主阈值下约 63% 的日子本就超标）
# 依赖：00_config.R、outputs/predictions/*
