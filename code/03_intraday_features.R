# Construct M8 predictors from hourly records observed by 23:00 on feature_date.
read_intraday_features <- function(path, feature_dates, min_hours) {
  feature_dates <- as.Date(feature_dates)
  days <- seq(as.Date("2010-01-01"), max(feature_dates), by = "day")
  raw <- read.csv(path, nrows = 24L * length(days), check.names = FALSE)
  stopifnot(nrow(raw) == 24L * length(days),
            all(sprintf("%04d-%02d-%02d", raw$year, raw$month, raw$day) ==
                  rep(format(days), each = 24L)),
            all(raw$hour == rep(0:23, length(days))))
  positions <- match(feature_dates, days)
  stopifnot(!anyNA(positions), !anyDuplicated(positions))
  hourly <- function(x) matrix(x, ncol = 24L, byrow = TRUE)[positions, , drop = FALSE]
  pm <- hourly(raw[["pm2.5"]])
  observed <- rowSums(is.finite(pm))
  stopifnot(all(observed >= min_hours))
  for (day in which(observed < 24L)) {
    pm[day, ] <- approx(0:23, pm[day, ], xout = 0:23, rule = 2)$y
  }
  avg <- function(x, first, last) rowMeans(x[, (first:last) + 1L, drop = FALSE])
  pressure <- hourly(raw$PRES)
  temp <- hourly(raw$TEMP)
  wind <- hourly(raw$cbwd)
  weights <- 0.30^(23:0)
  data.frame(
    pm_decay30 = drop(pm %*% (weights / sum(weights))),
    NW3 = avg(wind == "NW", 21, 23),
    SE3 = avg(wind == "SE", 21, 23),
    p_late = avg(pressure, 18, 23),
    pdiff2_4 = avg(pressure, 22, 23) - avg(pressure, 18, 19),
    tdiff2_4 = avg(temp, 22, 23) - avg(temp, 18, 19),
    pmdiff3_6 = avg(pm, 21, 23) - avg(pm, 15, 17),
    pressure_late_max = avg(pressure, 21, 23) - apply(pressure, 1L, max),
    temp_sd24 = apply(temp, 1L, sd) * sqrt(23 / 24)
  )
}

center_intraday <- function(data, centers) {
  as.data.frame(sweep(as.matrix(data[, names(centers), drop = FALSE]), 2L, centers, "-"))
}

fit_intraday_model <- function(train, features) {
  model_formula <- pm25_next ~ pm_decay30 + NW3 + SE3 + p_late + pdiff2_4 +
    tdiff2_4 + pmdiff3_6 + pressure_late_max + temp_sd24 +
    pm_decay30:NW3 + pm_decay30:pdiff2_4 + pm_decay30:pmdiff3_6 +
    NW3:tdiff2_4 + p_late:pdiff2_4
  environment(model_formula) <- baseenv()
  centers <- colMeans(train[, features, drop = FALSE])
  centered <- center_intraday(train, centers)
  centered$pm25_next <- train$pm25_next
  fit <- lm(model_formula, data = centered, na.action = na.fail)
  stopifnot(fit$rank == 15L, df.residual(fit) > 0)
  list(model = "M8", fit = fit, centers = centers)
}
