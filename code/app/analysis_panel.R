read_result <- function(directory, name, columns) {
  path <- file.path(directory, name)
  if (!file.exists(path)) return(NULL)
  data <- read.csv(path, fileEncoding = "UTF-8", stringsAsFactors = FALSE)
  if (!all(columns %in% names(data))) return(NULL)
  data
}

unavailable_result <- function() {
  tags$p(class = "analysis-unavailable", "暂无已生成的结果。复现命令见项目 README。")
}

result_table <- function(data, heading, labels) {
  if (is.null(data) || nrow(data) == 0L) return(unavailable_result())
  tags$div(
    class = "analysis-table-wrap",
    tags$table(
      class = "analysis-table",
      tags$caption(heading),
      tags$thead(tags$tr(lapply(labels, function(label) tags$th(scope = "col", label)))),
      tags$tbody(lapply(seq_len(nrow(data)), function(row) {
        cells <- lapply(data, function(column) as.character(column[[row]]))
        tags$tr(tags$th(scope = "row", cells[[1L]]), lapply(cells[-1L], tags$td))
      }))
    )
  )
}

existing_figure <- function(directory, name, alt, caption) {
  if (!file.exists(file.path(directory, name))) return(unavailable_result())
  tags$figure(
    class = "analysis-figure",
    tags$img(src = paste0("pm25-figures/", name), alt = alt, loading = "lazy"),
    tags$figcaption(caption)
  )
}

select_models <- function(data, models) {
  if (is.null(data) || !all(models %in% data$model)) return(NULL)
  data[match(models, data$model), , drop = FALSE]
}

regression_rows <- function(data, models) {
  data <- select_models(data, models)
  if (is.null(data)) return(NULL)
  data.frame(model = data$model, mae = sprintf("%.2f", data$MAE),
             rmse = sprintf("%.2f", data$RMSE), r2 = sprintf("%.3f", data$R2))
}

project_analysis <- function(repo_dir, config) {
  tables <- file.path(repo_dir, config$DIR_TABLES)
  figures <- file.path(repo_dir, config$DIR_FIGURES)
  if (dir.exists(figures)) addResourcePath("pm25-figures", figures)

  counts <- read_result(tables, "sample_counts.csv", c("stage", "n"))
  if (!is.null(counts)) {
    counts <- data.frame(stage = counts$stage, n = format(counts$n, big.mark = ",", trim = TRUE))
  }

  correlations <- read_result(tables, "desc_persistence.csv", c("metric", "value"))
  pearson <- correlations$value[correlations$metric == "pearson_r_today_next"]
  persistence_note <- if (length(pearson) == 1L && is.finite(pearson)) {
    sprintf("当天与次日日均 PM₂.₅ 的 Pearson 相关系数约为 %.2f，说明当天浓度可为次日预测提供信息。", pearson)
  } else {
    "散点图对照当天和次日浓度，右图显示日浓度随滞后天数变化的相关性。"
  }

  reg <- read_result(tables, "reg_compare.csv", c("model", "split", "MAE", "RMSE", "R2"))
  reg_validation <- regression_rows(reg[reg$split %in% "validation", ], c("M1", "M7", "M8"))
  ablation <- read_result(tables, "clf_feature_ablation.csv", c("model", "auc", "pr_auc", "brier"))
  ablation <- select_models(ablation, c("原气象模型", "加风向", "全特征 C2"))
  if (!is.null(ablation)) {
    ablation <- data.frame(
      model = ablation$model, auc = sprintf("%.3f", ablation$auc),
      pr_auc = sprintf("%.3f", ablation$pr_auc), brier = sprintf("%.3f", ablation$brier)
    )
  }
  schemes <- read_result(tables, "clf_threshold_schemes.csv",
                         c("model", "scheme", "threshold", "precision", "recall", "f1", "fp", "fn"))
  thresholds <- schemes[schemes$model %in% "C2" & schemes$scheme %in% c("max_f1", "recall80"), ]
  if (!is.null(thresholds) && nrow(thresholds)) {
    rule <- c(max_f1 = "最大 F1", recall80 = "召回率 ≥ 80% 时精确率最高")
    thresholds <- data.frame(
      rule = unname(rule[thresholds$scheme]), threshold = sprintf("%.0f%%", 100 * thresholds$threshold),
      precision = sprintf("%.3f", thresholds$precision), recall = sprintf("%.3f", thresholds$recall),
      f1 = sprintf("%.3f", thresholds$f1), fp = thresholds$fp, fn = thresholds$fn
    )
  }

  metrics <- read_result(tables, "final_metrics_test.csv",
                         c("model", "task", "split", "n", "MAE", "RMSE", "R2",
                           "threshold", "AUC", "precision", "recall", "F1", "FP", "FN"))
  metrics <- metrics[metrics$split %in% "test", ]
  reg_test <- regression_rows(metrics[metrics$task %in% "regression", ], c("M1", "M8"))
  clf_test <- select_models(metrics[metrics$task %in% "classification", ], c("C1", "C2", "C3"))
  test_n <- unique(metrics$n)
  if (!is.null(clf_test)) {
    clf_test <- data.frame(
      model = clf_test$model, label = c("> 60", "> 60", "> 150"),
      threshold = sprintf("%.0f%%", 100 * clf_test$threshold), auc = sprintf("%.3f", clf_test$AUC),
      precision = sprintf("%.3f", clf_test$precision), recall = sprintf("%.3f", clf_test$recall),
      f1 = sprintf("%.3f", clf_test$F1), fp = clf_test$FP, fn = clf_test$FN
    )
  }

  reg_coef <- read_result(tables, "reg_coefficients.csv", c("model", "term", "estimate"))
  reg_slope <- reg_coef$estimate[reg_coef$model %in% "M8" & reg_coef$term %in% "pm_decay30"]
  clf_coef <- read_result(tables, "clf_coef_or.csv", c("model", "term", "estimate"))
  clf_slope <- clf_coef$estimate[clf_coef$model %in% "C2" & clf_coef$term %in% "pm25_today"]
  reg_columns <- c("模型", "MAE（μg/m³）", "RMSE（μg/m³）", "R²")

  tabPanel(
    "数据与模型评估",
    value = "analysis",
    tags$div(
      class = "analysis-page",
      tags$header(
        class = "analysis-header",
        tags$p(class = "station-name", "北京美国使馆监测点"),
        tags$h1("数据与模型评估"),
        tags$p(class = "replay-muted", "2010–2012 年训练 · 2013 年选模与阈值 · 2014 年独立测试")
      ),
      tags$nav(
        class = "analysis-links", `aria-label` = "分析页目录",
        tags$a(href = "#data-prep", "样本筛选"),
        tags$a(href = "#data-explore", "数据探索"),
        tags$a(href = "#model-validation", "验证与优化"),
        tags$a(href = "#model-interpretation", "参数解读"),
        tags$a(href = "#model-test", "独立测试")
      ),
      tags$section(
        id = "data-prep", class = "analysis-section",
        tags$h2("样本筛选与配对"),
        tags$p(sprintf("每天至少 %d 小时有有效 PM₂.₅ 观测才计算日均值。特征日和次日均需满足门槛，按相邻日配对。",
                       config$MIN_HOURS)),
        result_table(counts, "2010–2014 年数据筛选结果", c("筛选步骤", "数量")),
        tags$details(
          class = "analysis-details",
          tags$summary("查看缺失分布与异常值处理"),
          existing_figure(
            figures, "eda_missing.png", "按年份和月份统计的小时观测缺失率及每日观测覆盖",
            "2010–2012 年的小时缺失率高于 2013–2014 年。日均值使用当日有效小时，覆盖不足的日期不参与配对。"
          ),
          tags$p("原始记录中有两条 PM₂.₅ 为 0 的观测，均在 2012 年 9 月 28 日。核查后保留并在数据字典中记录。")
        )
      ),
      tags$section(
        id = "data-explore", class = "analysis-section",
        tags$h2("数据探索"),
        existing_figure(figures, "eda_persistence.png",
                        "当天与次日 PM₂.₅ 浓度散点图及滞后自相关图", persistence_note)
      ),
      tags$section(
        id = "model-validation", class = "analysis-section",
        tags$h2("2013 年验证与优化"),
        tags$p("M1 为持续性基线，M7 使用日级特征。按验证集 RMSE 比较候选后选择使用日内特征的 M8。"),
        result_table(reg_validation, "回归模型对比", reg_columns),
        tags$p("固定 2013 年验证日期和高浓度标签，比较加入风向和雨雪累计读数前后的分类表现。"),
        result_table(ablation, "C2 特征对比", c("特征方案", "AUC", "PR-AUC", "Brier")),
        tags$p("C2 在召回率达到 80% 的候选阈值中选取精确率最高的阈值。表中误报和漏报来自同一批验证日期。"),
        result_table(thresholds, "C2 报警阈值对比",
                     c("规则", "概率阈值", "精确率", "召回率", "F1", "误报", "漏报")),
        existing_figure(figures, "clf_threshold_c2.png",
                        "C2 验证期两种报警阈值的比较图", "同一模型下，调高报警阈值会改变误报和漏报的取舍。")
      ),
      tags$section(
        id = "model-interpretation", class = "analysis-section",
        tags$h2("参数解读"),
        tags$div(
          class = "analysis-interpretation",
          tags$article(
            tags$h3("M8 · 浓度斜率"),
            if (length(reg_slope) == 1L && is.finite(reg_slope)) {
              tagList(
                tags$p(paste0("M8 先把各特征减去训练期均值，再构造交互项。晚间西北风占比、",
                              "晚间气压变化和晚间 PM₂.₅ 变化取各自训练期均值时，中心化后的值均为 0。")),
                tags$p(sprintf(paste0("在此条件下，其他特征固定，当天加权浓度每增加 10 μg/m³，",
                                      "拟合的次日浓度约增加 %.2f μg/m³。"), 10 * reg_slope))
              )
            } else unavailable_result()
          ),
          tags$article(
            tags$h3("C2 · 高浓度赔率"),
            if (length(clf_slope) == 1L && is.finite(clf_slope)) {
              tags$p(sprintf(paste0("月份和已纳入模型的气象条件相同时，当天日均 PM₂.₅ 每增加 10 μg/m³，",
                                   "模型给出的次日高浓度赔率约乘以 %.3f。"), exp(10 * clf_slope)))
            } else unavailable_result()
          )
        )
      ),
      tags$section(
        id = "model-test", class = "analysis-section",
        tags$h2("2014 年独立测试"),
        tags$p(if (length(test_n) == 1L) sprintf("各模型使用相同的 %d 个目标日，沿用冻结方案。", test_n)),
        result_table(reg_test, "回归 · 持续性基线与主模型", reg_columns),
        tags$p("C1 与 C2 使用同一高浓度标签。C3 使用重污染敏感性口径。"),
        result_table(clf_test, "分类 · 统一测试指标",
                     c("模型", "标签（μg/m³）", "报警概率阈值", "AUC", "精确率", "召回率", "F1", "误报", "漏报")),
        tags$aside(
          class = "analysis-limitations",
          tags$h3("应用局限"),
          tags$ul(
            tags$li("M8 在 2013 年验证期低估了部分突升日的污染峰值。"),
            tags$li("C2 在 2014 年测试期的平均预测概率为 69.6%，实际高浓度日占 62.0%，平均概率偏高。")
          )
        ),
        tags$p(
          class = "analysis-source",
          tags$a(
            href = "https://github.com/abbb-c/beijing-pm25/blob/main/outputs/tables/final_metrics_test.csv",
            target = "_blank",
            rel = "noopener noreferrer",
            "在 GitHub 查看 2014 年统一测试指标"
          )
        )
      )
    )
  )
}
