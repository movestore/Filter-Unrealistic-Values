library(move2)

test_data <- test_data("input3_move2loc_LatLon.rds")
n <- nrow(test_data)

test_that("range: values outside the accepted range are set to NA, events are kept", {
  actual <- rFunction(data = test_data, attr = "argos_altitude", filter_con = "range",
                      min_val = "0", max_val = "50")
  expect_s3_class(actual, "move2")
  expect_equal(nrow(actual), n)
  alt <- as.numeric(test_data$argos_altitude)
  out <- !is.na(alt) & (alt < 0 | alt > 50)
  expect_true(all(is.na(actual$argos_altitude[out])))
  expect_equal(actual$argos_altitude[!out], test_data$argos_altitude[!out])
  expect_s3_class(actual$argos_altitude, "units")
  expect_equal(sf::st_crs(actual), sf::st_crs(test_data))
})

test_that("a fixed number given as text keeps the unit of the attribute", {
  actual <- rFunction(data = test_data, attr = "argos_altitude", filter_con = ">",
                      filter_val = "50", setto = "value", set_val = "50")
  expect_s3_class(actual$argos_altitude, "units")
  expect_true(all(as.numeric(actual$argos_altitude) <= 50, na.rm = TRUE))
})

test_that("mean is taken from the realistic values only", {
  actual <- rFunction(data = test_data, attr = "argos_altitude", filter_con = ">",
                      filter_val = "50", setto = "mean")
  alt <- as.numeric(test_data$argos_altitude)
  expected <- mean(alt[!is.na(alt) & alt <= 50])
  expect_equal(unique(as.numeric(actual$argos_altitude)[!is.na(alt) & alt > 50]), expected)
})

test_that("mean and median of a count attribute are rounded to whole numbers", {
  d <- test_data
  d$n_count <- units::set_units(rep(c(1, 2, 4, 100), length.out = nrow(d)), "count")
  actual <- rFunction(data = d, attr = "n_count", filter_con = ">", filter_val = "50", setto = "mean")
  new_vals <- as.numeric(actual$n_count[as.numeric(d$n_count) > 50])
  expect_equal(unique(new_vals), round(mean(c(1, 2, 4))))
  expect_s3_class(actual$n_count, "units")
})

test_that("text conditions and the flag column work", {
  first <- as.character(test_data$argos_lc[!is.na(test_data$argos_lc)][1])
  actual <- rFunction(data = test_data, attr = "argos_lc", filter_con = "%in%",
                      filter_val = first, add_flag = TRUE)
  expect_true("argos_lc_adapted" %in% names(actual))
  expect_equal(sum(actual$argos_lc_adapted), sum(as.character(test_data$argos_lc) == first, na.rm = TRUE))
  expect_true(all(is.na(actual$argos_lc[actual$argos_lc_adapted])))
})

test_that("NA values are never unrealistic and do not cause errors", {
  d <- test_data
  d$alt_na <- d$argos_altitude
  d$alt_na[1:3] <- NA
  actual <- rFunction(data = d, attr = "alt_na", filter_con = "!%in%", filter_val = "0", add_flag = TRUE)
  expect_false(any(actual$alt_na_adapted[1:3]))
  unchanged <- rFunction(data = d, attr = "alt_na", filter_con = ">", filter_val = "1e9")
  expect_equal(unchanged$alt_na, d$alt_na)
})

test_that("wrong settings stop with an error", {
  expect_error(rFunction(data = test_data, attr = "not_there", filter_con = ">", filter_val = "1"))
  expect_error(rFunction(data = test_data, attr = NULL, filter_con = ">", filter_val = "1"))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = ">", filter_val = NULL))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = "range"))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = "contains", filter_val = "1"))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = ">", filter_val = "1", setto = "value", set_val = "abc"))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = ">", filter_val = "1", setto = "value"))
  expect_error(rFunction(data = test_data, attr = "argos_altitude", filter_con = ">", filter_val = "1", setto = "50"))
  expect_error(rFunction(data = test_data, attr = "timestamp", filter_con = ">", filter_val = "2000-01-01"))
})

test_that("attribute names differing only in case or separators are accepted", {
  expected <- rFunction(data = test_data, attr = "argos_altitude", filter_con = ">", filter_val = "50")
  expect_equal(rFunction(data = test_data, attr = "Argos.Altitude", filter_con = ">", filter_val = "50"), expected)
  expect_equal(rFunction(data = test_data, attr = "argos altitude", filter_con = ">", filter_val = "50"), expected)
})

test_that("misspelled attribute names stop with a suggestion", {
  expect_error(rFunction(data = test_data, attr = "argos_altitde", filter_con = ">", filter_val = "1"),
               "Did you mean: 'argos_altitude'")
  expect_error(rFunction(data = test_data, attr = "altitude", filter_con = ">", filter_val = "1"),
               "Did you mean: 'argos_altitude'")
  d <- test_data
  d$Argos.Altitude <- d$argos_altitude
  expect_error(rFunction(data = d, attr = "argos altitude", filter_con = ">", filter_val = "1"),
               "Did you mean")
})

test_that("empty input returns NULL", {
  expect_null(rFunction(data = test_data[0, ], attr = "argos_altitude", filter_con = ">", filter_val = "1"))
})
