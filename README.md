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

组员分工待定。项目包含数据处理与探索、浓度回归、预警分类和 Shiny 原型四项工作。

## 复现 EDA

首次运行前在 R 中执行 `install.packages(c("ggplot2", "scales", "gridExtra"))`，然后在仓库根目录运行：

```sh
Rscript code/02_eda.R
```

脚本会生成 `outputs/figures/eda_*.png`、`outputs/tables/desc_*.csv` 和 `docs/eda_findings.md`。`code/run_all.R` 也会自动调用该脚本，因此完整复现前需安装上述三个包。

## 运行历史回放原型

首次运行前在 R 中执行 `install.packages("shiny")`。然后在仓库根目录打开 R，运行：

```r
shiny::runApp("code/app")
```

选择目标日可查看前一天的观测、次日预测浓度、高浓度概率和预警状态。点击「查看实测」后可对照次日实测。页面开放训练期和验证期的日期，并读取仓库中的逐日预测与选定阈值。

回归回放优先读取 [PR #11](https://github.com/abbb-c/beijing-pm25/pull/11) 的 M8 预测。预测表尚无 M8 时使用 M7。选定模型缺少某个日期的预测时，页面显示「暂无预测」。

如需重新生成回放数据，先在 R 中执行 `install.packages("pROC")`，再从仓库根目录运行：

```sh
Rscript code/01_prepare_daily.R
Rscript code/03_regression.R
Rscript code/04_classification.R
```

重新启动 Shiny 后会读取生成的文件。以上流程用于训练期和验证期，2014 年最终测试待全组冻结方案后单独运行：

```sh
Rscript code/04_classification.R --split=test
```

该命令只把测试预测写入 `outputs/predictions/clf_c1_test.csv`、`clf_c2_test.csv`、`clf_c3_test.csv`，把测试指标写入 `outputs/tables/clf_test_metrics.csv`；默认的 `Rscript code/04_classification.R` 只运行 train + validation，不会覆盖这些测试产物。
