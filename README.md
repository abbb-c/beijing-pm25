# 北京单站 PM2.5 次日日均浓度预测与高污染预警

**研究问题**：在只掌握当天 PM2.5 浓度与日历信息时，加入当天气象信息，能在多大程度上改善次日日均浓度预测与高浓度预警？

**对照结构**：朴素基线（次日 = 当天）→ + 日历（月份）→ + 气象（TEMP / DEWP / PRES / Iws）。

## 数据

| 项目 | 内容 |
|---|---|
| 来源 | UCI Machine Learning Repository, *Beijing PM2.5 Data*（dataset 381） |
| 原始文件 | `data/raw/PRSA_data_2010.1.1-2014.12.31.csv` |
| 规模 | 43,824 行 × 13 列，逐小时，2010-01-01 至 2014-12-31 |
| PM2.5 监测点 | 美国驻华大使馆（北京朝阳区） |
| 气象来源 | 首都机场（NOAA ISD 站号 545110） |
| 缺失 | 仅 `pm2.5` 缺 2,067 条（4.7%），其余字段无缺失 |

引用：Liang X, Zou T, Guo B, Li S, Zhang H, Zhang S, Huang H, Chen SX. *Assessing Beijing's PM2.5 pollution: severity, weather impact, APEC and winter heating.* Proceedings of the Royal Society A, 2015.

## 目录

```
beijing-pm25/
├── data/
│   ├── raw/            原始数据唯一副本，只读，永不修改
│   ├── processed/      01 生成的日表与建模表
│   └── data_dictionary.md
├── code/
│   ├── 00_config.R     全局常量（小时门槛、阈值、划分年份、路径）
│   ├── 01_prepare_daily.R  原始小时表 → 日表 → 建模表（唯一接口）
│   ├── 02_eda.R        探索性可视化
│   ├── 03_regression.R 回归建模与诊断
│   ├── 04_classification.R 分类建模与阈值选择
│   ├── 05_evaluate.R   统一计算最终指标
│   ├── run_all.R       一键复现
│   └── app/app.R       原型系统（历史回放）
├── outputs/            figures / tables / models / predictions / logs
├── docs/               会议记录、冻结记录、报告、PPT
└── video/              项目视频
```

## 复现

```bash
Rscript code/run_all.R
Rscript -e "shiny::runApp('code/app')"
```

## 分工

| 成员 | 主责 | 脚本 | 报告章节 |
|---|---|---|---|
| A | 数据与探索 | 00 / 01 / 02 | 数据与预处理、探索分析 |
| B | 回归与诊断 | 03 | 浓度预测与回归解读 |
| C | 分类与阈值 | 04 | 高浓度分类与预警 |
| D | 原型与集成 | 05 / run_all / app | 系统应用与局限 |

## 状态

- [x] 结构骨架
- [ ] 01 日表与建模表
- [ ] 02 探索性分析
- [ ] 03 回归
- [ ] 04 分类
- [ ] 05 统一评估
- [ ] 原型
