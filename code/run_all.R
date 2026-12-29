# 从仓库根目录运行 Rscript code/run_all.R，重建训练和验证产物。
run_all <- function() {
  if (!file.exists("code/00_config.R")) {
    stop("请从仓库根目录运行 Rscript code/run_all.R。", call. = FALSE)
  }

  started <- Sys.time()
  log_dir <- "outputs/logs"
  dir.create(log_dir, recursive = TRUE, showWarnings = FALSE)
  log_path <- tempfile(
    pattern = paste0("run_all_", format(started, "%Y%m%d_%H%M%S"), "_"),
    tmpdir = log_dir, fileext = ".log"
  )
  log_line <- function(...) {
    line <- paste0(format(Sys.time(), "%Y-%m-%d %H:%M:%S %z"), " ", paste0(...))
    cat(line, "\n", file = log_path, append = TRUE, sep = "")
    cat(line, "\n", sep = "")
  }
  elapsed <- function(since) as.numeric(difftime(Sys.time(), since, units = "secs"))

  status <- "FAILED"
  log_line("START run_all | ", R.version.string, " | ", R.version$platform)
  log_line("日志文件：", log_path)
  on.exit(log_line(sprintf("%s run_all | 耗时 %.2f 秒", status, elapsed(started))), add = TRUE)

  run_step <- function(label, action) {
    started <- Sys.time()
    log_line("START ", label)
    tryCatch(
      withCallingHandlers(force(action), warning = function(w) {
        log_line("WARNING ", label, " | ", conditionMessage(w))
      }),
      error = function(e) {
        log_line(sprintf("FAILED %s | 耗时 %.2f 秒 | %s",
                         label, elapsed(started), conditionMessage(e)))
        stop(e)
      }
    )
    log_line(sprintf("OK %s | 耗时 %.2f 秒", label, elapsed(started)))
  }

  run_step("00 项目配置", source("code/00_config.R", encoding = "UTF-8"))
  run_step("01 共享日表", source("code/01_prepare_daily.R", encoding = "UTF-8"))
  run_step("02 探索性分析", source("code/02_eda.R", encoding = "UTF-8"))
  run_step("03 回归训练与验证", {
    source("code/03_regression.R", encoding = "UTF-8")
    run_regression()
  })
  run_step("04 分类训练与验证", source("code/04_classification.R", encoding = "UTF-8"))
  run_step("05 统一验证评估", source("code/05_evaluate.R", encoding = "UTF-8"))

  run_step("06 产物核对与样本汇总", {
    artifacts <- c(
      file.path(DIR_PROCESSED, c("daily_all.csv", "daily_model.csv")),
      file.path(DIR_FIGURES, c("eda_missing.png", "eda_persistence.png", "clf_threshold_c2.png")),
      file.path(DIR_PREDICTIONS, c("reg_replay.csv", "reg_m8.csv", "clf_c2.csv")),
      file.path(DIR_TABLES, c("sample_counts.csv", "split_positives.csv", "clf_threshold.csv",
                              "reg_compare.csv", "clf_metrics.csv", "final_metrics.csv"))
    )
    size <- file.info(artifacts)$size
    unavailable <- artifacts[is.na(size) | size <= 0]
    if (length(unavailable)) {
      stop("缺少有效产物：", paste(unavailable, collapse = "、"), call. = FALSE)
    }

    counts <- read.csv(file.path(DIR_TABLES, "sample_counts.csv"), fileEncoding = "UTF-8")
    splits <- read.csv(file.path(DIR_TABLES, "split_positives.csv"))
    validation <- read.csv(file.path(DIR_TABLES, "final_metrics.csv"))
    validation_n <- splits$n[splits$split == "validation"]
    if (length(validation_n) != 1L || !nrow(validation) ||
        !all(validation$split == "validation") ||
        !all(c("M8", "C2") %in% validation$model) || !all(validation$n == validation_n)) {
      stop("统一验证汇总缺少主模型，或验证样本数与日表划分不一致。", call. = FALSE)
    }

    for (i in seq_len(nrow(counts))) {
      log_line("数据 | ", counts$stage[i], "：", counts$n[i])
    }
    for (split in c("train", "validation", "test")) {
      log_line("划分 | ", split, "：", splits$n[splits$split == split])
    }
    log_line("验证汇总行数：", nrow(validation), " | 2014 留出测试只记录样本数。")
  })
  status <- "OK"
  invisible(log_path)
}

run_all()
