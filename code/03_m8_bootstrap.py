"""复现报告 4.2.1 中新增交互项与新增主效应的验证 RMSE 降幅（单位 μg/m³）。

仓库根目录运行 python code/03_m8_bootstrap.py
需要 NumPy 和可从 PATH 调用的 Rscript（也可用 --rscript 指定路径）。
复用项目 R 代码拟合模型，用 NumPy PCG64 重现原实验的配对抽样。
分别输出 reg_m8_interaction_bootstrap.csv 和 reg_m8_bootstrap.csv，
不运行独立测试或修改模型。
"""
import argparse
import csv
import io
import os
import subprocess
from datetime import date
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
BLOCK_DAYS = 14

# 训练和中心化参数来自同一训练集。删去两项主效应后重新拟合，保留五项交互。
FIT = r"""
source("code/00_config.R", encoding = "UTF-8")
source("code/03_intraday_features.R", encoding = "UTF-8")
source("code/03_regression.R", encoding = "UTF-8")
days <- read_regression_data(file.path(DIR_PROCESSED, "daily_model.csv"),
                             FEAT_BASE, SPLIT_TRAIN, SPLIT_VALID)
x <- read_intraday_features(RAW_FILE, days$feature_date, MIN_HOURS)
d <- cbind(days, x)
train <- d[d$split == "train", ]
valid <- d[d$split == "validation", ]
full <- fit_intraday_model(train, names(x))
centered <- center_intraday(train, full$centers)
centered$pm25_next <- train$pm25_next
reduced <- full
reduced$fit <- lm(update(formula(full$fit), . ~ . - pressure_late_max - temp_sd24),
                  data = centered, na.action = na.fail)
stopifnot(reduced$fit$rank == full$fit$rank - 2L)
# 固定七个主效应，从五项模型删除 z4、z5 后重新拟合前三项模型。
three <- reduced
three$fit <- lm(update(formula(reduced$fit), . ~ . - NW3:tdiff2_4 - p_late:pdiff2_4),
                data = centered, na.action = na.fail)
stopifnot(three$fit$rank == reduced$fit$rank - 2L)
p <- data.frame(target_date = valid$target_date, y = valid$pm25_next,
                three = predict_concentration(three, valid),
                reduced = predict_concentration(reduced, valid),
                m8 = predict_concentration(full, valid))
ref <- read.csv(file.path(DIR_PREDICTIONS, "reg_m8.csv"))
ref <- ref[ref$split == "validation", ]
stopifnot(!anyDuplicated(ref$target_date), nrow(ref) == nrow(p))
ref <- ref[match(p$target_date, as.Date(ref$target_date)), ]
stopifnot(all(as.Date(ref$target_date) == p$target_date),
          all(abs(p$y - ref$y_true) < 1e-8), all(abs(p$m8 - ref$y_pred) < 1e-8))
write.csv(p, stdout(), row.names = FALSE)
"""


def squared_errors(rows):
    # 保留缺测日的日历位置，避免把缺测前后的观测当作相邻日。
    dates = [date.fromisoformat(r["target_date"]) for r in rows]
    year = dates[0].year
    first = date(year, 1, 1)
    days = (date(year + 1, 1, 1) - first).days
    # 三个模型共享同一验证日历。reduced 是七个主效应加五个交互项。
    columns = ("three", "reduced", "m8")
    errors = np.full((len(columns), days), np.nan)
    for day, row in zip(dates, rows):
        if day.year != year:
            raise ValueError("Expected a single validation year")
        i = (day - first).days
        errors[:, i] = (np.array([float(row[k]) for k in columns]) - float(row["y"])) ** 2
    if not np.all(np.isfinite(errors).sum(axis=1) == len(rows)):
        raise ValueError("Duplicate validation dates or non-finite predictions")
    return year, errors


def bootstrap(errors, repeats, seed):
    # 配对循环分块。两模型共用抽样日期，块跨年末时回到年初。
    n = errors.shape[1]
    blocks = (n + BLOCK_DAYS - 1) // BLOCK_DAYS
    rng = np.random.Generator(np.random.PCG64(seed))
    starts = rng.integers(0, n, size=(repeats, blocks, 1), dtype=np.int64)
    idx = ((starts + np.arange(BLOCK_DAYS)) % n).reshape(repeats, -1)[:, :n]
    # 固定两组预测，每轮各自计算 RMSE 后相减。正值表示增加两项后误差更小。
    base, expanded = np.sqrt(np.nanmean(errors, axis=1))
    draws = [np.sqrt(np.nanmean(e[idx], axis=1)) for e in errors]
    low, high = np.quantile(draws[0] - draws[1], [0.025, 0.975])
    return base, expanded, base - expanded, low, high


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rscript", default="Rscript")
    args = parser.parse_args()
    env = os.environ.copy()
    # Windows 上 R 无法识别某些终端继承的 Unix 区域设置。
    if os.name == "nt" and env.get("LC_ALL") in {"C.UTF-8", "C.utf8"}:
        env["LC_ALL"] = "English_United States.utf8"
    result = subprocess.run([args.rscript, "--vanilla", "-"], cwd=ROOT,
                            env=env, input=FIT, stdout=subprocess.PIPE, text=True, check=True)
    rows = list(csv.DictReader(io.StringIO(result.stdout)))
    year, errors = squared_errors(rows)
    tables = ROOT / "outputs/tables"
    tables.mkdir(parents=True, exist_ok=True)

    def write_comparison(filename, pair, labels, repeats, seed):
        stats = bootstrap(pair, repeats, seed)
        path = tables / filename
        with path.open("w", encoding="utf-8", newline="") as out:
            writer = csv.writer(out, lineterminator="\n")
            writer.writerow(["split", "year", "n", "calendar_days", "block_days",
                             "repeats", "seed", *labels, "rmse_gain", "ci95_low", "ci95_high"])
            writer.writerow(["validation", year, len(rows), pair.shape[1], BLOCK_DAYS,
                             repeats, seed, *(f"{v:.9f}" for v in stats)])
        print(path.read_text(encoding="utf-8"), end="")

    # 各自从原实验种子开始，保留原主效应对照表的列名与精度。
    write_comparison("reg_m8_interaction_bootstrap.csv", errors[:2],
                     ("rmse_three", "rmse_five"), repeats=4000, seed=217)
    write_comparison("reg_m8_bootstrap.csv", errors[1:],
                     ("rmse_reduced", "rmse_m8"), repeats=3000, seed=23)


if __name__ == "__main__":
    main()
