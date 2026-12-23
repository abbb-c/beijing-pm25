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
