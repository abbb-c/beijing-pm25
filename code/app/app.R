library(shiny)

# Run from the repository root with shiny::runApp("code/app").
repo_dir <- if (file.exists("code/00_config.R")) "." else "../.."
config <- new.env()
sys.source(file.path(repo_dir, "code", "00_config.R"), envir = config)

daily_path <- file.path(repo_dir, config$DIR_PROCESSED, "daily_model.csv")
if (!file.exists(daily_path)) {
  stop("缺少共享日表。请在仓库根目录运行 Rscript code/01_prepare_daily.R。")
}

daily <- read.csv(daily_path, colClasses = c(
  feature_date = "character", target_date = "character"
))
required <- c("feature_date", "target_date", "split", "pm25_today",
              "valid_hours_today", "pm25_next", "high_pm25_next",
              "TEMP", "DEWP", "PRES", "Iws")
if (!all(required %in% names(daily)) || anyNA(daily$target_date) ||
    anyDuplicated(daily$target_date)) {
  stop("共享日表的必需字段缺失，或目标日期缺失或重复。")
}

# Hold out the 2014 test period until the team freezes its models.
replay <- daily[daily$split %in% c("train", "validation"), ]
replay <- replay[order(replay$target_date, decreasing = TRUE), ]
if (nrow(replay) == 0L) {
  stop("共享日表没有可回放的训练或验证日期。")
}
default_date <- if ("2013-01-01" %in% replay$target_date) {
  "2013-01-01"
} else {
  replay$target_date[1]
}

format_value <- function(value, digits = 1) {
  if (is.na(value)) "缺失" else formatC(value, format = "f", digits = digits)
}

ui <- fluidPage(
  lang = "zh-CN",
  title = "北京 PM₂.₅ 历史回放",
  tags$head(tags$style(HTML("
    body { background: #f3f6f8; color: #152938;
      font-family: 'Segoe UI', 'Microsoft YaHei', sans-serif; line-height: 1.6; }
    .replay-page { max-width: 1040px; margin: 42px auto; }
    .replay-header { background: #153344; color: white; border-radius: 16px;
      padding: 28px 32px; margin-bottom: 20px; }
    .replay-header h1 { font-size: 32px; font-weight: 650; margin: 0 0 8px; }
    .replay-header p { color: #d5e7ef; margin: 0; }
    .replay-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr));
      gap: 16px; align-items: stretch; }
    .replay-card { background: #fff; border: 1px solid #dce5eb;
      border-radius: 12px; padding: 20px; }
    .replay-card h2 { font-size: 18px; font-weight: 650; margin: 0 0 12px; }
    .replay-muted { color: #4a606e; }
    .replay-value { font-size: 30px; font-weight: 650; color: #15495c;
      font-variant-numeric: tabular-nums; }
    .replay-unit { font-size: 14px; font-weight: 400; }
    .replay-metrics { margin-top: 14px; }
    .replay-metrics div { display: flex; justify-content: space-between; gap: 10px;
      border-top: 1px solid #e7edf0; padding: 6px 0; }
    .replay-metrics dt, .replay-metrics dd { margin: 0; }
    .replay-card .btn { margin-top: 8px; }
    .replay-footnote { margin-top: 14px; }
    @media (max-width: 760px) {
      .replay-page { margin: 16px auto; }
      .replay-grid { grid-template-columns: 1fr; }
      .replay-header { padding: 22px; }
    }
  "))),
  tags$main(
    class = "replay-page",
    tags$header(
      class = "replay-header",
      tags$h1("北京 PM₂.₅ 历史回放"),
      tags$p("北京美国使馆监测点 · 次日日均浓度与高浓度预警")
    ),
    selectizeInput(
      "target_date", "选择目标日期",
      choices = NULL,
      options = list(create = FALSE), width = "260px"
    ),
    tags$p(class = "replay-muted", "当前可回放训练期和验证期的有效日期。"),
    tags$div(
      class = "replay-grid",
      tags$section(class = "replay-card", tags$h2("预测时已知"), uiOutput("known")),
      tags$section(
        class = "replay-card",
        tags$h2("模型预测"),
        tags$dl(
          class = "replay-metrics",
          tags$div(tags$dt("次日浓度"), tags$dd("待接入")),
          tags$div(tags$dt("高浓度概率"), tags$dd("待接入"))
        )
      ),
      tags$section(
        class = "replay-card",
        tags$h2("次日实测"),
        uiOutput("observed"),
        actionButton("reveal", "查看目标日实测", class = "btn-primary")
      )
    ),
    tags$p(
      class = "replay-muted replay-footnote",
      sprintf("历史回测以日均浓度 > %s μg/m³ 为高浓度。", config$TH_MAIN)
    )
  )
)

server <- function(input, output, session) {
  updateSelectizeInput(session, "target_date", choices = replay$target_date,
                       selected = default_date, server = TRUE)

  selected <- reactive({
    row <- match(input$target_date, replay$target_date)
    req(length(row) == 1L, !is.na(row))
    replay[row, ]
  })
  revealed_date <- reactiveVal(NULL)

  observeEvent(input$target_date, revealed_date(NULL), priority = 1)
  observeEvent(input$reveal, revealed_date(selected()$target_date), ignoreInit = TRUE)

  output$known <- renderUI({
    day <- selected()
    tags$div(
      tags$p(class = "replay-muted", paste("特征日", day$feature_date)),
      tags$p(class = "replay-value", format_value(day$pm25_today, 2),
             tags$span(class = "replay-unit", " μg/m³")),
      tags$dl(
        class = "replay-metrics",
        tags$div(tags$dt("有效观测"), tags$dd(paste(day$valid_hours_today, "小时"))),
        tags$div(tags$dt("平均气温"), tags$dd(paste(format_value(day$TEMP), "°C"))),
        tags$div(tags$dt("平均露点"), tags$dd(paste(format_value(day$DEWP), "°C"))),
        tags$div(tags$dt("平均气压"), tags$dd(paste(format_value(day$PRES), "hPa"))),
        tags$div(
          tags$dt(title = "按当天逐小时 Iws 记录计算的均值", "累积风速日均值"),
          tags$dd(paste(format_value(day$Iws, 2), "m/s"))
        )
      )
    )
  })

  output$observed <- renderUI({
    day <- selected()
    if (!identical(revealed_date(), day$target_date)) {
      return(tags$p(class = "replay-muted", "实测结果已隐藏。"))
    }
    tags$div(
      tags$p(class = "replay-muted", paste("目标日", day$target_date)),
      tags$p(class = "replay-value", format_value(day$pm25_next, 2),
             tags$span(class = "replay-unit", " μg/m³")),
      tags$p(if (day$high_pm25_next == 1L) "超过项目阈值" else "未超过项目阈值")
    )
  })
}

shinyApp(ui = ui, server = server)
