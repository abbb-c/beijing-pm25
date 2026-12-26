# 方案冻结记录

在查看 2014 年测试集结果之前填写本文件，并打 git 标签。此后任何改动都要重新开一节。

## 冻结 1 · 2026-12-25

A（HRX）、B（ZRY）、C（ZZY）和 D（组长）已确认以下方案。冻结前仅使用 2013 年验证集选择模型和概率阈值。

- Git 标签为 `model-freeze-v1`。确认时的模型与数据代码版本为 `46eedf2937aa2a0595acade44079943a5864db66`。
- 按目标日切分。2010–2012 年训练（957 条），2013 年验证（357 条），2014 年留出测试（350 条）。用特征日结束前可取得的观测预测次日。
- 主回归模型为 M8，预测次日 PM₂.₅ 日均浓度（μg/m³）。使用特征日的 PM₂.₅ 加权均值与晚间变化、晚间西北风和东南风占比、晚间气压与相对日最高气压、晚间气压和气温变化、全天气温波动，以及下方 M8 交付记录列明的五项交互。按 2013 年验证 RMSE 最小选定 M8。M1（当天日均浓度）为持续性基线，保留 M7 作为日级特征模型对照。
- 主分类模型为 Logistic 回归 C2，标签为目标日 PM₂.₅ 日均浓度严格大于 **60 μg/m³**。特征为当天日均 PM₂.₅、月份（分类变量）、当天 `TEMP`、`DEWP`、`PRES`、`Iws` 日均值、NW/NE/SE 风向占比及当天降雨、降雪最大累计读数。风向以 `cv` 为参照。C1（当天日均 PM₂.₅ 和月份）为分类基线。
- C2 报警概率阈值为 **0.60**，预测概率大于或等于该值时报警。2013 年验证集在 0.01–0.99 的概率网格上，以 0.01 为步长搜索，在召回率至少为 0.80 的候选中选精确率最高者，并列时依次选召回率更高、阈值更高者。
- C3 保留为敏感性分析，沿用 C2 的特征和阈值选择规则，标签为目标日 PM₂.₅ 日均浓度严格大于 **150 μg/m³**。C1、C3 冻结的概率阈值分别为 **0.50、0.17**。
- 2014 年评估沿用训练期拟合的模型和上述概率阈值。测试预测和汇总单独保存。冻结时尚未运行 2014 年模型评估。

### 冻结时的 2013 年验证结果

| 回归模型 | MAE（μg/m³） | RMSE（μg/m³） | R² |
|---|---:|---:|---:|
| M1 持续性基线 | 56.48 | 78.86 | 0.097 |
| M7 日级模型 | 48.50 | 70.22 | 0.284 |
| M8 主模型 | 36.77 | 51.88 | 0.609 |

| 分类模型 | AUC | PR-AUC | Brier | 概率阈值 | 精确率 | 召回率 | F1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| C1 基线 | 0.672 | 0.793 | 0.210 | 0.50 | 0.701 | 0.837 | 0.763 |
| C2 主模型 | 0.830 | 0.896 | 0.157 | 0.60 | 0.825 | 0.811 | 0.818 |
| C3 敏感性分析 | 0.824 | 0.522 | 0.133 | 0.17 | 0.394 | 0.824 | 0.533 |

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

本节为 2026-12-24 的冻结候选记录；2014 测试结果见文末「C 分类 2014 年独立测试结果」。默认运行只覆盖 2010–2012 训练集（957 行）和 2013 验证集（357 行）；2014 测试通过显式 `--split=test` 单独运行并单独保存产物。

- **C1（基准，>60 μg/m³）**：`pm25_today + 月份`，AUC 0.672，PR-AUC 0.793，Brier 0.210，阈值 0.50，验证集精确率 0.701、召回率 0.837、F1 0.763。
- **C2（主模型，>60 μg/m³）**：C1 + 四个气象日均值 + `wind_nw_share`、`wind_ne_share`、`wind_se_share` + `rain_acc_hours_max`、`snow_acc_hours_max`；AUC 0.830，PR-AUC 0.896，Brier 0.157，阈值 0.60，验证集精确率 0.825、召回率 0.811、F1 0.818、lift 1.265。
- **C3（重污染敏感性，>150 μg/m³）**：特征同 C2；AUC 0.824，PR-AUC 0.522，Brier 0.133，阈值 0.17，验证集精确率 0.394、召回率 0.824、F1 0.533、lift 1.899。
- 前三列风向占比进入模型，`wind_cv_share` 作为参照类别不进入公式（四列占比之和为 1，全放会完全共线）；雨雪字段取当天 `Ir` / `Is` 最大累计读数，不是毫米降水量，可能含跨日累积。
- C2/C3 与 B 的最新回归候选 M7 使用相同的新增气象特征，便于按相同特征集对照回归和分类结果。
- 冻结时本地脚本 `code/04_classification.R` 的 SHA-256 为 `61c773aa7a3c7e2911a62399a29458f2ec324671b8079e7cb8585c3ecdf9e70e`。全组冻结的 Git 标签待确认。

### 特征消融与最终特征选择（validation，n = 357，同一批日期、同一 >60 标签）

全部模型均只用 2010–2012 训练集（957 行）拟合，在完全相同的 2013 年验证集 357 个日期上评估，目标均为 `high_pm25_next`（>60 μg/m³）。

| 模型 | 特征变化 | AUC | PR-AUC | Brier |
|---|---|---:|---:|---:|
| 原气象模型 | `pm25_today` + 月份 + `TEMP` + `DEWP` + `PRES` + `Iws` | 0.738 | 0.833 | 0.189 |
| 加风向 | 原气象模型 + `wind_nw_share`、`wind_ne_share`、`wind_se_share` | 0.820 | 0.890 | 0.162 |
| 加风向+降雨 | 加风向 + `rain_acc_hours_max` | 0.827 | 0.892 | 0.158 |
| 加风向+降雪 | 加风向 + `snow_acc_hours_max` | 0.822 | 0.892 | 0.161 |
| **全特征 C2** | 加风向 + `rain_acc_hours_max` + `snow_acc_hours_max` | **0.830** | **0.896** | **0.157** |

最终特征选择依据：原气象模型加入风向后，AUC 从 0.738 提升到 0.820，PR-AUC 从 0.833 提升到 0.890，Brier 从 0.189 降到 0.162，增益最大且方向稳定；在风向基础上分别加入降雨或降雪，AUC/PR-AUC 均继续改善或持平、Brier 均下降；同时加入降雨和降雪的全特征 C2 在三项指标上均最好（AUC 0.830、PR-AUC 0.896、Brier 0.157），因此最终保留 C2 全特征模型。整个比较未使用 2014 测试集。

### 两套阈值方案并列与团队选择（C2，validation，n = 357）

| 方案 | 阈值 | TP / FP / FN / TN | 精确率 | 召回率 | F1 | 报警率 | lift |
|---|---:|---|---:|---:|---:|---:|---:|
| 最大 F1 | 0.39 | 222 / 70 / 11 / 54 | 0.760 | 0.953 | 0.846 | 81.8% | 1.165 |
| **召回率 ≥ 0.80 下取最高精确率** | **0.60** | **189 / 40 / 44 / 84** | **0.825** | **0.811** | 0.818 | **64.1%** | **1.265** |

团队选择依据：在 65.3% 的高基准率下，最大 F1 会把阈值压到 0.39，报警率升到 81.8%（222+70=292/357），虽然漏报减少到 11 天，但误报 70 天、精确率仅 0.760，预警几乎变成“天天报警”，实际可用性差。`recall ≥ 0.80` 方案先保证召回率下限，再在满足条件的阈值中取精确率最高者：阈值 0.60 时误报从 70 降到 40、精确率从 0.760 升到 0.825、lift 从 1.165 升到 1.265、报警率从 81.8% 降到 64.1%；代价是召回率从 0.953 降到 0.811、漏报从 11 升到 44、F1 低 0.028。两套方案完整并列保存在 [clf_threshold_schemes.csv](../outputs/tables/clf_threshold_schemes.csv)。

### Shiny 接口约定与联调（C2）

- **预测表**：页面读取 [outputs/predictions/clf_c2.csv](../outputs/predictions/clf_c2.csv)（同一版本、仅 train + validation）。列：`model, split, target_date, y_true, y_prob`；筛选 `model == "C2"`（train + validation 共 1,314 行）后按 `target_date` 与 `daily_model.csv` 或 `reg_replay.csv` 左连接。
- **选定阈值**：读取 [clf_threshold.csv](../outputs/tables/clf_threshold.csv)，筛选 `model == "C2" & selected == 1`，恰有唯一 1 行，其 `threshold = 0.60`（来自 2013 validation 的 `recall80` 规则）；报警判定为 `y_prob >= threshold`。如需在页面中并列展示两套方案，读取 [clf_threshold_schemes.csv](../outputs/tables/clf_threshold_schemes.csv)，筛选 `model == "C2"`，其中 `scheme == "recall80"` 为团队采用方案，`team_selected == 1`。
- **字段映射**：`clf_c2$target_date`（YYYY-MM-DD）↔ `daily_model$target_date` ↔ `reg_replay$target_date`；`clf_c2$split` ↔ `reg_replay$split`（`train` / `validation`）；`clf_c2$y_prob` 为次日 >60 μg/m³ 的概率；`clf_c2$y_true` 为真实标签，页面在“查看实测”前不要展示，实测浓度取自 `daily_model$pm25_next` / `high_pm25_next`。
- **联调样例**：[clf_replay_example.csv](examples/clf_replay_example.csv)，日期与回归样例一致（2013-01-01、2013-01-02、2013-01-03）。C2 三行 `y_prob` 分别为 0.5840、0.1211、0.1882，`y_true` 均为 0，可按 `target_date` 与 [reg_replay_example.csv](examples/reg_replay_example.csv) 对齐验证。

在仓库根目录运行 `Rscript code/04_classification.R`，使用 `data/processed/daily_model.csv` 重新生成交付文件。

| 用途 | 路径 |
|---|---|
| 分类预测（C1/C2/C3，仅 train + validation） | [outputs/predictions/](../outputs/predictions/) 下的 `clf_c1.csv`、`clf_c2.csv`、`clf_c3.csv` |
| 特征消融表 | [clf_feature_ablation.csv](../outputs/tables/clf_feature_ablation.csv) |
| 特征消融图 | [clf_feature_ablation.png](../outputs/figures/clf_feature_ablation.png) |
| 两套阈值方案并列 | [clf_threshold_schemes.csv](../outputs/tables/clf_threshold_schemes.csv) |
| 阈值扫描明细 | [clf_threshold.csv](../outputs/tables/clf_threshold.csv) |
| 分类指标 | [clf_metrics.csv](../outputs/tables/clf_metrics.csv) |
| 校准分箱 | [clf_calibration.csv](../outputs/tables/clf_calibration.csv) |
| 系数与 OR | [clf_coef_or.csv](../outputs/tables/clf_coef_or.csv) |
| 概率场景表 | [clf_scenario.csv](../outputs/tables/clf_scenario.csv) |
| Shiny 联调样例（C2，与回归同日期） | [clf_replay_example.csv](examples/clf_replay_example.csv) |
| ROC / PR 图 | [clf_roc_pr.png](../outputs/figures/clf_roc_pr.png) |
| 校准图 | [clf_calibration.png](../outputs/figures/clf_calibration.png) |
| 阈值—指标图（C2 双阈值竖线 + FP/FN 权衡） | [clf_threshold_c2.png](../outputs/figures/clf_threshold_c2.png) |
| 阈值—指标图（C3 双阈值竖线 + FP/FN 权衡） | [clf_threshold_c3.png](../outputs/figures/clf_threshold_c3.png) |

默认运行 `Rscript code/04_classification.R` 只生成 train + validation 的预测、指标和图表，不会覆盖测试产物。方案冻结并打标签后，显式运行 `Rscript code/04_classification.R --split=test`，测试预测单独保存为 `outputs/predictions/clf_c1_test.csv`、`clf_c2_test.csv`、`clf_c3_test.csv`，测试指标单独保存为 `outputs/tables/clf_test_metrics.csv`。

## B 日内特征回归候选（2026-12-24）

B 推荐 M8 供全组冻结评审。训练期为 2010–2012 年（957 条），验证期为 2013 年（357 条），按目标日期划分。共享日表提供配对日期与实测标签，新增特征仅使用特征日 23 时及以前的小时观测。特征日 PM₂.₅ 缺测用当天有效小时线性插值，边界沿用最近有效值。

M8 在浓度原尺度上拟合普通多元线性回归，共 14 个回归项（不含截距）。原始观测为 PM₂.₅、风向、气压和气温。

| 主效应 | 定义 |
|---|---|
| `pm_decay30` | 特征日 24 小时 PM₂.₅ 加权均值，23 时向前每小时乘 0.30 并归一化 |
| `NW3`、`SE3` | 21–23 时西北风和东南风占比，其余方向为参照 |
| `p_late` | 18–23 时平均气压 |
| `pdiff2_4`、`tdiff2_4` | 22–23 时均值减 18–19 时均值，分别计算气压和气温 |
| `pmdiff3_6` | 21–23 时 PM₂.₅ 均值减 15–17 时均值 |
| `pressure_late_max` | 21–23 时平均气压减特征日最高气压 |
| `temp_sd24` | 特征日 24 小时气温的总体标准差 |

主效应减去训练期均值后构造五项交互，分别为 `pm_decay30` 与 `NW3`、`pdiff2_4`、`pmdiff3_6`，`NW3` 与 `tdiff2_4`，以及 `p_late` 与 `pdiff2_4`。输出浓度下限为零。

| 模型 | 2013 验证 MAE（μg/m³） | RMSE（μg/m³） | R² |
|---|---:|---:|---:|
| M1 | 56.48 | 78.86 | 0.097 |
| M3 | 50.90 | 72.76 | 0.231 |
| M7 | 48.50 | 70.22 | 0.284 |
| M8 | 36.77 | 51.88 | 0.609 |

相同普通回归公式追加晚间相对最高气压、全天气温波动后，验证 RMSE 从 52.522 降至 51.876。基于 M8 追加降雨计数为正的小时数后为 51.869，追加降雪对应小时数后为 51.913，同时追加两项后为 51.907。计数为正的小时数为观测代理量。考虑收益和复杂度，M8 选用四类观测。训练年份加权版本的验证 RMSE 为 51.853，约比 M8 低 0.023，交付采用普通最小二乘。2013 年结果用于候选比较，独立测试留待全组冻结。

在 2013 年验证集中，前一日 21–23 时 PM₂.₅ 平均浓度 ≤150 μg/m³、次日实测浓度 >200 μg/m³ 的 4 天中，M8 的预测均低于 200 μg/m³，表明 M8 在这些突升日低估了污染峰值。预警系统是否漏报，由 C2 的分类概率和报警阈值另行判断。

- 在仓库根目录运行 `Rscript code/03_regression.R`。脚本版本以提交记录中的 `code/03_regression.R` 和 `code/03_intraday_features.R` 为准。
- [回放文件](../outputs/predictions/reg_replay.csv)包含 M1–M8。D 可筛选 `model == "M8"`，按 `target_date` 和 `split` 匹配分类文件。[三个联调样例](examples/reg_replay_example.csv)沿用 C2 样例的目标日期。2013-01-01 的 M8 预测为 44.72 μg/m³。
- [M8 逐日预测](../outputs/predictions/reg_m8.csv)、[模型文件](../outputs/models/reg_m8.rds)和[回归指标](../outputs/tables/reg_compare.csv)仅涉及训练和验证。诊断包括[残差与拟合值](../outputs/figures/reg_resid_fitted.png)、[残差自相关](../outputs/figures/reg_resid_acf.png)、[Cook 距离](../outputs/figures/reg_resid_cook.png)、[系数区间](../outputs/tables/reg_coefficients.csv)和 [VIF](../outputs/tables/reg_vif.csv)。M8 训练残差的一日自相关约为 −0.010。

## B 回归独立测试与回放核对

基于 model-freeze-v1 的训练期 M8 模型，在仓库根目录单独运行 `Rscript code/03_regression_test.R`。沿用冻结的中心化参数和系数。2014 年按目标日计 350 条，M8 的 MAE 为 32.94 μg/m³，RMSE 为 47.18 μg/m³，R² 为 0.665。同期 M1 延续基线的 MAE 为 51.53 μg/m³，RMSE 为 72.91 μg/m³，R² 为 0.199。见[测试汇总](../outputs/tables/reg_test.csv)和[M8 测试逐日预测](../outputs/predictions/reg_m8_test.csv)。

在 b93da2b 的 Shiny 页面用 Edge 回放 2013 年验证日期，逐日核对 reg_replay.csv 的 M8、clf_c2.csv 的 C2 和 daily_model.csv 的实测值。页面数值均与文件按显示精度取舍后的结果一致。报警条件为概率 ≥60%，实测高浓度条件为日均浓度 >60 μg/m³。切换日期后实测自动隐藏，点击“查看实测”后显示对应日期的结果。

| 目标日 | M8 预测（μg/m³） | C2 概率 | 实测（μg/m³） | 页面判断 |
| --- | ---: | ---: | ---: | --- |
| 2013-01-01 | 44.72 | 58.4% | 16.50 | 未触发，正确 |
| 2013-01-08 | 150.84 | 60.3% | 131.75 | 触发，正确 |
| 2013-01-24 | 102.14 | 93.3% | 28.92 | 触发，误报 |

## C 分类 2014 年独立测试结果（2026-12-25）

在冻结 1 方案、2026-12-25 确认并打 `model-freeze-v1` 标签之后，才通过显式命令 `Rscript code/04_classification.R --split=test` 运行一次测试入口（默认运行只处理 train + validation）。模型、特征和阈值均沿用冻结配置（C1 0.50、C2 0.60、C3 0.17），未根据 2014 测试结果调整任何参数。2014 测试集为 350 天：C1/C2 的正例 217 天（62.0%），C3 的正例 62 天（17.7%）。

### 2014 年测试集结果

| 模型 | 标签 | 阈值 | AUC | PR-AUC | Brier | 精确率 | 召回率 | F1 | 报警率 | TP / FP / FN / TN |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| C1 基线 | >60 | 0.50 | 0.669 | 0.766 | 0.217 | 0.690 | 0.829 | 0.753 | 74.6% | 180 / 81 / 37 / 52 |
| C2 主模型 | >60 | 0.60 | 0.796 | 0.861 | 0.183 | 0.744 | 0.857 | 0.797 | 71.4% | 186 / 64 / 31 / 69 |
| C3 敏感性 | >150 | 0.17 | 0.798 | 0.542 | 0.116 | 0.321 | 0.806 | 0.459 | 44.6% | 50 / 106 / 12 / 182 |

### 与 2013 年验证集对比（同一模型与阈值）

| 模型 | 数据集 | AUC | PR-AUC | Brier | 精确率 | 召回率 | F1 | 报警率 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C2 主模型 | validation 2013 | 0.830 | 0.896 | 0.157 | 0.825 | 0.811 | 0.818 | 64.1% |
| C2 主模型 | test 2014 | 0.796 | 0.861 | 0.183 | 0.744 | 0.857 | 0.797 | 71.4% |
| C3 敏感性 | validation 2013 | 0.824 | 0.522 | 0.133 | 0.394 | 0.824 | 0.533 | 43.4% |
| C3 敏感性 | test 2014 | 0.798 | 0.542 | 0.116 | 0.321 | 0.806 | 0.459 | 44.6% |

测试集完整指标单独写入 [outputs/tables/clf_test_metrics.csv](../outputs/tables/clf_test_metrics.csv)，测试逐日概率单独保存在 `outputs/predictions/clf_c1_test.csv`、`clf_c2_test.csv`、`clf_c3_test.csv`（各 350 行，仅 `split == "test"`）。默认的 [clf_metrics.csv](../outputs/tables/clf_metrics.csv) 和 `clf_c1.csv`、`clf_c2.csv`、`clf_c3.csv` 仍只包含 train + validation，默认运行不会覆盖测试产物。阈值扫描、校准、特征消融仍只在 validation 上计算。

按评审意见补充：脚本默认 `RUN_TEST <- FALSE`，常规运行 `Rscript code/04_classification.R` 只处理 train + validation；2014 测试入口改为显式 `Rscript code/04_classification.R --split=test`，测试预测写入 `outputs/predictions/clf_c1_test.csv`、`clf_c2_test.csv`、`clf_c3_test.csv`，测试指标写入 `outputs/tables/clf_test_metrics.csv`。已实测确认：默认运行不会覆盖上述测试文件。修改后脚本 SHA-256 为 `5d61acd6c13e03818a6c4786f5e339a4316ba5e243dca38d65e5e06f23db0d9c`。

### 结果解读与局限

1. **C2 的排序能力仍保留且明显优于 C1**：test AUC 0.796、PR-AUC 0.861，高于 C1 的 0.669 / 0.766；在冻结阈值 0.60 下召回率 0.857（命中 186/217 天）、精确率 0.744、F1 0.797。
2. **主要下降在精确率和概率校准，而不是区分度崩溃**：AUC 从 0.830 降到 0.796，精确率从 0.825 降到 0.744，报警率从 64.1% 升到 71.4%（350 天报警 250 天，误报 64 天）。2014 年平均预测概率 0.696，高于实际阳性率 0.620，说明概率整体偏高。
3. **观测到测试期误差结构与概率水平变化**：2014 年实际阳性率 62.0%（2013 年 65.3%）、>150 比例 17.7%（2013 年 20.7%）；2014 年 `TEMP`、`DEWP` 均值更高、`Iws` 更低、NW 风占比更低、降雨更少。同时，2014 年平均预测概率 0.696，高于实际阳性率 0.620；2014 年 6 月实际阳性率 39% 而报警率 82%、8 月实际 41% 而报警率 83%。这些观测说明 2014 年平均预测概率偏高，但尚不能确认气象变化、排放或政策是主要原因；气象分布变化仅列为可能解释之一，需要更多外部数据或进一步校准检验才能确认。
4. **C3 仍只作为重污染敏感性分析**：>150 正例少（62 天），在 0.17 阈值下召回率 0.806 但精确率仅 0.321、误报 106 天；其 PR-AUC 仍只有 0.542，主结论应仍以 C2（>60）为准。
5. **纪律说明**：2014 测试只运行一次，未用测试结果回调模型、特征或阈值；上述下降作为固定阈值跨年部署的局限写入报告。若要面向未来部署，应使用最近年份数据做滚动重校准或重新确定阈值，并监控报警率变化。
