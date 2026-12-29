# 北京单站 PM₂.₅ 次日日均浓度预测与高浓度预警

《统计分析与建模》期末项目。

## 研究问题

已知当天 PM₂.₅ 日均浓度后，加入已观测的气象信息，能在多大程度上改善次日浓度预测和高浓度预警？

- 回归任务：使用多元线性回归预测次日 PM₂.₅ 日均浓度。
- 分类任务：使用 Logistic 回归估计次日 PM₂.₅ 日均浓度超过 60 μg/m³ 的概率。该浓度阈值用于历史回测。
- 时间划分：按目标日期划分，2010–2012 年训练，2013 年验证，2014 年测试。

## 数据来源

Song Chen (2015), [Beijing PM2.5](https://archive.ics.uci.edu/dataset/381/beijing+pm2+5+data), UCI Machine Learning Repository。DOI: [10.24432/C5JS49](https://doi.org/10.24432/C5JS49)。数据采用 CC BY 4.0 许可。

数据包含北京美国使馆监测点的逐小时 PM₂.₅ 浓度及北京首都国际机场的对应气象记录。

## 小组协作

| 成员 | 分工 | 代表交付 |
|---|---|---|
| 黄如萱 | 共享日表、EDA、独立复现 | [气象字段](https://github.com/abbb-c/beijing-pm25/pull/7) · [EDA](https://github.com/abbb-c/beijing-pm25/pull/16) |
| 赵睿妍 | 浓度回归、诊断与独立测试 | [M8 回归](https://github.com/abbb-c/beijing-pm25/pull/11) · [回归测试](https://github.com/abbb-c/beijing-pm25/pull/19) |
| 张子原 | 高浓度分类、概率阈值与独立测试 | [分类模型](https://github.com/abbb-c/beijing-pm25/pull/10) · [分类测试](https://github.com/abbb-c/beijing-pm25/pull/18) |
| 徐京（组长） | Shiny 原型、统一评估与系统验收 | [预测接入](https://github.com/abbb-c/beijing-pm25/pull/12) · [统一测试结果](https://github.com/abbb-c/beijing-pm25/pull/20) |

## 项目分章报告

- [背景、数据处理与探索性分析](docs/A_report.docx)
- [浓度回归与诊断](docs/B_report.docx)
- [分类预警与阈值](docs/C_report.docx)
- [原型、项目总结与团队协作](docs/D_报告.docx)

## 运行 Shiny 原型

首次运行在 R 中安装依赖。

```r
install.packages(c("shiny", "ggplot2", "scales", "gridExtra", "pROC"))
```

在仓库根目录打开 R 并运行。

```r
shiny::runApp("code/app")
```

- **历史回放**开放训练期和验证期日期，展示前一天的已知观测、次日预测浓度、高浓度概率和预警状态。点击「查看实测」可以对照目标日实测。默认使用 M8 与 C2，缺少 M8 时读取 M7。主预警对应次日实测日均浓度超过 60 μg/m³ 的事件，C2 预测概率达到 60% 时触发预警。
- **数据与模型评估**展示样本筛选、缺失与异常值处理、浓度持续性、2013 年验证集的模型与阈值对照、参数解读，以及 2014 年独立测试结果。页面使用脚本已生成的图表和指标。
- 可以按[系统验收记录](docs/system_acceptance.md)复查两个验证期回放案例。

## 从原始数据复现

在仓库根目录执行以下命令，从原始小时数据重建共享日表、EDA 图表、训练与验证预测以及验证集汇总。重新启动 Shiny 后会读取重建产物。

```sh
Rscript code/run_all.R
```

每次运行都会在 `outputs/logs/` 生成一份 `run_all_*.log`，记录 R 版本、各步骤耗时、样本数和产物核对结果。看到末尾的 `OK run_all` 表示全部步骤完成。若某步失败，脚本会停止并返回非零退出状态，日志会标出失败步骤及原因。日志由本地运行生成。

2014 年留出测试有独立入口。若只需用已提交的测试预测复算最终汇总，仅运行最后一条命令。冻结方案见[冻结记录](docs/frozen.md)。

```sh
Rscript code/03_regression_test.R
Rscript code/04_classification.R --split=test
Rscript code/05_evaluate.R --split=test
```

统一结果见 [2014 年最终测试指标](outputs/tables/final_metrics_test.csv)。报告和 PPT 使用此表；2013 年指标用于解释选模与概率阈值。
