# 方案冻结记录

在查看 2014 年测试集结果之前填写本文件，并打 git 标签。此后任何改动都要重新开一节。

## 冻结 1 —— 待填

- 日期：
- git 标签：
- 训练 / 验证 / 测试：
- 特征集（M2）：
- 特征集（M3）：
- 主阈值：
- 敏感性阈值：
- 报警概率阈值（validation 集选出）：
- 阈值选择规则：

### 当时已知的验证集结果

| 模型 | 指标 | 值 |
|---|---|---|
| | | |

## B 回归交付与冻结候选（2026-12-23）

以下为 PR #6 的首轮验证记录。本轮新增气象字段后的选模与回放接口见文末最新记录。

全组冻结待 C 补齐报警概率阈值并确认冻结版本。当前交付覆盖按目标日期划分的 2010–2012 年训练集和 2013 年验证集，样本数分别为 957 和 357。2014 年的 350 条测试样本待全组冻结后用于最终评估。

- M1 持续性基线，直接用当天日均浓度预测次日浓度。
- M2 使用当天日均浓度和月份（分类变量）。M3 在 M2 基础上加入当天的 `TEMP`、`DEWP`、`PRES`、`Iws`。M2/M3 用训练集拟合对数响应，使用训练残差估计 Duan smearing 因子，将预测还原为 μg/m³。
- 以验证集 RMSE 最小选择 **M3** 为 Shiny 回放的回归模型，保留 M1/M2 用于对照。M3 相对 M2 的验证 MAE 和 RMSE 分别下降 4.49% 和 3.80%。
- 本地脚本 `code/03_regression.R` 的 SHA-256 为 `7344e1f17923c99aac2009adc9c0625546f29b701949d62f28546998b6ecce39`。全组冻结的 Git 标签待确认。

| 模型 | 2013 验证 MAE（μg/m³） | 2013 验证 RMSE（μg/m³） |
|---|---:|---:|
| M1 | 56.48 | 78.86 |
| M2 | 53.29 | 75.63 |
| M3 | 50.90 | 72.76 |

在仓库根目录运行 `Rscript code/03_regression.R`，使用 `data/processed/daily_model.csv` 重新生成交付文件。

| 用途 | 路径 |
|---|---|
| Shiny 正式回归读入 | [reg_replay.csv](../outputs/predictions/reg_replay.csv) |
| 接口联调样例 | [reg_replay_example.csv](examples/reg_replay_example.csv) |
| 回归指标 | [reg_compare.csv](../outputs/tables/reg_compare.csv) |
| 训练残差对拟合值 | [reg_resid_fitted.png](../outputs/figures/reg_resid_fitted.png) |
| 训练残差日历日自相关 | [reg_resid_acf.png](../outputs/figures/reg_resid_acf.png) |

正式文件包含 `target_date`、`split`、`model`、`y_pred`。日期为 YYYY-MM-DD，每个 `split + model + target_date` 对应一行，`y_pred` 为 μg/m³。Shiny 默认筛选 `model == "M3"`，与分类结果按 `target_date` 和 `split` 对齐。样例取正式文件中 2013-01-01、2013-01-02、2013-01-03 的三条真实 M3 验证预测，C 可使用相同日期提供分类样例。

## B 气象候选特征验证与选模更新（2026-12-23）

以 PR #7 合入的共享日表（`7ab84e817ea660a97036620926c4f6d9c31f63dc`）为输入。已核对新增字段前后的 1,826 条自然日、1,664 条配对日及原有列值完全一致，并从原始小时记录独立复算 1,664 条配对样本的六个新增字段。所有候选模型使用相同的 957 条训练样本和 357 条 2013 年验证样本，2014 年测试期尚未预测。

M1–M3 保留原有定义。M4–M7 沿用 M3 的对数响应和 Duan smearing 预测流程，仅增加当天气象特征。风向模型含截距，使用 NW、NE、SE 三类小时占比，以 `wind_cv_share`（静风或风向多变）为参照。降雨、降雪候选分别使用特征日 `Ir`、`Is` 的最大累计读数，按数据字典解释为可能含跨日累积的观测计数。M7 同时加入降雨与降雪，检验两类变量在同一模型中的增益。

| 模型 | 相对原 M3 的特征变化 | 2013 验证 MAE（μg/m³） | 2013 验证 RMSE（μg/m³） | R² |
|---|---|---:|---:|---:|
| M3 | 原气象特征 | 50.90 | 72.76 | 0.231 |
| M4 | 加 NW、NE、SE 风向占比 | 49.45 | 71.74 | 0.253 |
| M5 | M4 加 `rain_acc_hours_max` | 48.72 | 70.71 | 0.274 |
| M6 | M4 加 `snow_acc_hours_max` | 49.26 | 71.34 | 0.261 |
| M7 | M4 同时加 `rain_acc_hours_max` 和 `snow_acc_hours_max` | **48.50** | **70.22** | **0.284** |

按 2013 年验证集 RMSE 最小的规则，回归选择 **M7**。相对 M3，M7 的验证 MAE 下降 4.72%，RMSE 下降 3.49%。相对 M4，M5 的 RMSE 下降 1.44%，M6 的 RMSE 下降 0.57%；M7 相比 M5 的 MAE 和 RMSE 进一步下降 0.45% 和 0.69%。最终回归候选特征为 `pm25_today`、分类变量 `month`、`TEMP`、`DEWP`、`PRES`、`Iws`、`wind_nw_share`、`wind_ne_share`、`wind_se_share`、`rain_acc_hours_max` 和 `snow_acc_hours_max`。

训练诊断图比较 M2、M3 与 M7。M7 的一日残差相关为 0.091（M3 为 0.173），仍需留意残差时间相关和气温、露点的多重共线性（M7 的 VIF 分别为 26.34 和 20.48）。系数、95% 区间、VIF 和 Cook 距离供报告分析使用。

- 复现命令：在仓库根目录运行 `Rscript code/03_regression.R`。
- 完整七模型训练与验证结果：[reg_compare.csv](../outputs/tables/reg_compare.csv)。
- 诊断：[残差与拟合值](../outputs/figures/reg_resid_fitted.png)、[残差自相关](../outputs/figures/reg_resid_acf.png)、[Cook 距离](../outputs/figures/reg_resid_cook.png)、[系数与置信区间](../outputs/tables/reg_coefficients.csv)、[VIF](../outputs/tables/reg_vif.csv)。
- 回放文件仍为 [reg_replay.csv](../outputs/predictions/reg_replay.csv)，四列接口保持一致，包含 M1–M7 共 9,198 条训练与验证预测。D 默认筛选 `model == "M7"`，按 `target_date` 和 `split` 与分类结果匹配。评估使用 `outputs/predictions/reg_m1.csv` 至 `reg_m7.csv` 中的实测与预测值。
- [最新接口样例](examples/reg_replay_example.csv) 仍使用 2013-01-01、2013-01-02、2013-01-03，M7 预测分别为 81.42、34.29、43.71 μg/m³。
- 回归脚本 SHA-256：`939b1bcd7e38dd3989043416c872b8757e033c65c227752f3916d6600735aad3`；配置文件 SHA-256：`c1ccc32b79dbfee524da22446308782a579142a541a107d4704d9a416fa8d3ed`。全组冻结版本和报警概率阈值待 C/D 确认，之后单独执行 2014 年最终测试。

## C 分类交付与冻结候选（2026-12-24）

全组冻结待确认；当前交付只覆盖 2010–2012 训练集（957 行）和 2013 验证集（357 行），2014 测试集（350 行）尚未运行评估，待冻结确认并打标签后才开启 `RUN_TEST <- TRUE`。

- **C1（基准，>60 μg/m³）**：`pm25_today + 月份`，AUC 0.672，PR-AUC 0.793，Brier 0.210，阈值 0.50，验证集精确率 0.701、召回率 0.837、F1 0.763。
- **C2（主模型，>60 μg/m³）**：C1 + 四个气象日均值 + `wind_nw_share`、`wind_ne_share`、`wind_se_share` + `rain_acc_hours_max`、`snow_acc_hours_max`；AUC 0.830，PR-AUC 0.896，Brier 0.157，阈值 0.60，验证集精确率 0.825、召回率 0.811、F1 0.818、lift 1.265。
- **C3（重污染敏感性，>150 μg/m³）**：特征同 C2；AUC 0.824，PR-AUC 0.522，Brier 0.133，阈值 0.17，验证集精确率 0.394、召回率 0.824、F1 0.533、lift 1.899。
- 前三列风向占比进入模型，`wind_cv_share` 作为参照类别不进入公式（四列占比之和为 1，全放会完全共线）；雨雪字段取当天 `Ir` / `Is` 最大累计读数，不是毫米降水量，可能含跨日累积。
- 阈值规则为 validation 上 `recall ≥ 0.80` 下取精确率最高（并列取召回率更高）；0.5 阈值参照：C2 精确率 0.791、召回率 0.876、F1 0.831、报警率 72.3%；C3 精确率 0.543、召回率 0.338。
- C2/C3 与 B 的最新回归候选 M7 使用相同的新增气象特征，便于按相同特征集对照回归和分类结果。
- 本地脚本 `code/04_classification.R` 的 SHA-256 为 `390e7fd40a9acbbf38fcd576803dc1696ae666c667b4787171d818c2b9898088`。全组冻结的 Git 标签待确认。

在仓库根目录运行 `Rscript code/04_classification.R`，使用 `data/processed/daily_model.csv` 重新生成交付文件。

| 用途 | 路径 |
|---|---|
| 分类预测（C1/C2/C3，仅 train + validation） | [outputs/predictions/](../outputs/predictions/) 下的 `clf_c1.csv`、`clf_c2.csv`、`clf_c3.csv` |
| 阈值扫描明细 | [clf_threshold.csv](../outputs/tables/clf_threshold.csv) |
| 分类指标 | [clf_metrics.csv](../outputs/tables/clf_metrics.csv) |
| 校准分箱 | [clf_calibration.csv](../outputs/tables/clf_calibration.csv) |
| 系数与 OR | [clf_coef_or.csv](../outputs/tables/clf_coef_or.csv) |
| 概率场景表 | [clf_scenario.csv](../outputs/tables/clf_scenario.csv) |
| ROC / PR 图 | [clf_roc_pr.png](../outputs/figures/clf_roc_pr.png) |
| 校准图 | [clf_calibration.png](../outputs/figures/clf_calibration.png) |
| 阈值—指标图 | [clf_threshold.png](../outputs/figures/clf_threshold.png) |

预测文件列为 `model, split, target_date, y_true, y_prob`，日期为 YYYY-MM-DD；与回归结果可按 `target_date` 和 `split` 对齐。方案冻结并打标签后，将脚本中的 `RUN_TEST <- FALSE` 改为 `TRUE` 再运行一次，即可补出 test 集预测和指标。
