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
default_year <- substr(default_date, 1L, 4L)
default_month <- substr(default_date, 6L, 7L)
default_day <- substr(default_date, 9L, 10L)
months_by_year <- lapply(split(replay$target_date, substr(replay$target_date, 1L, 4L)),
                        function(dates) sort(unique(substr(dates, 6L, 7L))))
days_by_month <- lapply(split(substr(replay$target_date, 9L, 10L),
                             substr(replay$target_date, 1L, 7L)), sort)

format_value <- function(value, digits = 1) {
  if (is.na(value)) "缺失" else formatC(value, format = "f", digits = digits)
}

weather_readout <- function(label, value, unit, label_hint = NULL) {
  tags$div(
    class = "weather-reading",
    tags$dt(title = label_hint, label),
    tags$dd(value, tags$span(class = "reading-unit", paste0(" ", unit)))
  )
}

ui <- fluidPage(
  lang = "zh-CN",
  title = "北京 PM₂.₅ 历史回放",
  tags$head(tags$link(rel = "stylesheet", href = "replay.css")),
  tags$main(
    class = "replay-page",
    tags$header(
      class = "station-header",
      tags$div(
        class = "station-intro",
        tags$p(class = "station-name", "北京美国使馆监测点"),
        tags$h1("PM₂.₅ 历史回放"),
        tags$p(class = "replay-muted", "次日日均浓度与高浓度预警")
      ),
      tags$fieldset(
        class = "replay-picker",
        tags$legend("目标日期"),
        tags$div(
          class = "date-fields",
          selectInput("target_year", "年", choices = names(months_by_year),
                      selected = default_year, selectize = FALSE, width = "100%"),
          selectInput("target_month", "月", choices = months_by_year[[default_year]],
                      selected = default_month, selectize = FALSE, width = "100%"),
          selectInput("target_day", "日", choices = days_by_month[[substr(default_date, 1L, 7L)]],
                      selected = default_day, selectize = FALSE, width = "100%")
        ),
        tags$p(class = "replay-muted",
               sprintf("训练与验证日期 · %s–%s",
                       min(config$SPLIT_TRAIN), config$SPLIT_VALID))
      )
    ),
    tags$section(
      class = "known-section",
      tags$h2("预测时已知"),
      uiOutput("known")
    ),
    tags$div(
      class = "result-grid",
      tags$section(
        class = "result-panel forecast-panel",
        tags$div(class = "result-heading", tags$h2("模型预测"),
                 tags$span(class = "status-note", "待接入")),
        tags$dl(
          class = "forecast-readings",
          weather_readout("次日浓度", "—", "μg/m³"),
          weather_readout("高浓度概率", "—", "%")
        )
      ),
      tags$section(
        class = "result-panel observed-panel",
        tags$div(
          class = "result-heading", tags$h2("目标日实测"),
          actionButton("reveal", "查看实测", class = "btn-primary",
                       `aria-controls` = "observed")
        ),
        tags$div(`aria-live` = "polite", uiOutput("observed"))
      )
    ),
    tags$p(
      class = "replay-muted replay-footnote",
      sprintf("高浓度回测阈值 · 日均 > %s μg/m³", config$TH_MAIN)
    )
  )
)

server <- function(input, output, session) {
  month_key <- reactive({
    req(input$target_year, input$target_month)
    months <- months_by_year[[input$target_year]]
    req(length(months) > 0L)
    month <- if (input$target_month %in% months) input$target_month else months[1L]
    paste(input$target_year, month, sep = "-")
  })

  select_available_day <- function(days) {
    req(input$target_day)
    earlier <- days[days <= input$target_day]
    if (length(earlier)) tail(earlier, 1L) else days[1L]
  }

  observeEvent(input$target_year, {
    months <- months_by_year[[input$target_year]]
    updateSelectInput(session, "target_month", choices = months,
                      selected = substr(month_key(), 6L, 7L))
  }, ignoreInit = TRUE)

  observeEvent(month_key(), {
    days <- days_by_month[[month_key()]]
    updateSelectInput(session, "target_day", choices = days,
                      selected = select_available_day(days))
  }, ignoreInit = TRUE)

  selected <- reactive({
    month <- month_key()
    target <- paste(month, select_available_day(days_by_month[[month]]), sep = "-")
    row <- match(target, replay$target_date)
    req(!is.na(row))
    replay[row, ]
  })
  revealed_date <- reactiveVal(NULL)

  observeEvent(selected()$target_date, revealed_date(NULL), priority = 1)
  observeEvent(input$reveal, {
    target <- selected()$target_date
    revealed_date(if (identical(revealed_date(), target)) NULL else target)
  }, ignoreInit = TRUE)
  observe({
    label <- if (is.null(revealed_date())) "查看实测" else "收起实测"
    updateActionButton(session, "reveal", label = label)
  })

  output$known <- renderUI({
    day <- selected()
    tags$div(
      class = "known-card",
      tags$div(
        class = "concentration-panel",
        tags$p(class = "concentration-date", paste("特征日", day$feature_date)),
        tags$p(class = "replay-value", format_value(day$pm25_today, 2),
               tags$span(class = "reading-unit", " μg/m³")),
        tags$p(class = "concentration-caption",
               sprintf("PM₂.₅ 日均 · 有效观测 %s 小时", day$valid_hours_today))
      ),
      tags$dl(
        class = "weather-readings",
        weather_readout("平均气温", format_value(day$TEMP), "°C"),
        weather_readout("平均露点", format_value(day$DEWP), "°C"),
        weather_readout("平均气压", format_value(day$PRES), "hPa"),
        weather_readout("累积风速日均值", format_value(day$Iws, 2), "m/s",
                        "按当天逐小时 Iws 记录计算的均值")
      )
    )
  })

  output$observed <- renderUI({
    day <- selected()
    if (!identical(revealed_date(), day$target_date)) {
      return(tags$p(class = "replay-muted observation-empty", "实测结果已隐藏。"))
    }
    above_threshold <- day$high_pm25_next == 1L
    tags$div(
      class = if (above_threshold) "observation-result above" else "observation-result within",
      tags$p(class = "replay-value", format_value(day$pm25_next, 2),
             tags$span(class = "reading-unit", " μg/m³")),
      tags$div(
        tags$p(class = "replay-muted", day$target_date),
        tags$p(
          class = "observation-status",
          if (above_threshold) "超过项目阈值" else "未超过项目阈值"
        )
      )
    )
  })
}

shinyApp(ui = ui, server = server)
