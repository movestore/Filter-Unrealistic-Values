library("move2")
library("units")

## Adapt Unrealistic Values
## Finds events where one chosen event attribute has an unrealistic value and
## replaces only that value (NA, mean, median or a fixed value).
## Events are never removed. To remove events, use the App "Remove Outliers".

## ---------------------------------------------------------------------------
## Helper functions
## ---------------------------------------------------------------------------

# TRUE if a setting was left empty (NULL, {}, NA or blank text)
is_empty_setting <- function(v) {
  is.null(v) || length(v) == 0 ||
    (length(v) == 1 && (is.na(v) || trimws(as.character(v)) == ""))
}

# Kind of attribute: "number" (also with units), "time", "text" or "unsupported"
attribute_kind <- function(x) {
  if (inherits(x, "sfc")) return("unsupported")
  if (inherits(x, "POSIXt")) return("time")
  if (inherits(x, "units") || inherits(x, "integer64") || is.numeric(x)) return("number")
  if (is.character(x) || is.factor(x) || is.logical(x)) return("text")
  "unsupported"
}

# Split a comma-separated setting into trimmed, non-empty values
split_values <- function(v) {
  vals <- trimws(strsplit(as.character(v), ",", fixed = TRUE)[[1]])
  vals[vals != ""]
}

parse_numbers <- function(v, setting_name) {
  num <- suppressWarnings(as.numeric(v))
  if (any(is.na(num))) {
    stop(paste0("Setting '", setting_name, "': '", paste(v[is.na(num)], collapse = "', '"),
                "' is not a number, but the selected attribute is numeric."), call. = FALSE)
  }
  num
}

parse_times <- function(v, setting_name) {
  secs <- vapply(v, function(s) {
    t <- as.POSIXct(s, tz = "UTC", optional = TRUE,
                    tryFormats = c("%Y-%m-%d %H:%M:%OS", "%Y-%m-%d %H:%M", "%Y-%m-%d"))
    as.numeric(t)
  }, numeric(1), USE.NAMES = FALSE)
  if (any(is.na(secs))) {
    stop(paste0("Setting '", setting_name, "': '", paste(v[is.na(secs)], collapse = "', '"),
                "' is not a valid timestamp. Please use the format 'YYYY-mm-dd HH:MM:SS' (UTC)."),
         call. = FALSE)
  }
  .POSIXct(secs, tz = "UTC")
}

# Convert setting text to values of the same kind as the attribute
parse_values <- function(v, kind, setting_name) {
  switch(kind,
         number = parse_numbers(v, setting_name),
         time = parse_times(v, setting_name),
         text = v)
}

# Attribute values in a form that can be compared with the parsed settings
comparable <- function(x, kind) {
  switch(kind,
         number = as.numeric(x),   # values in the attribute's own units
         time = x,
         text = as.character(x))
}

# Returns a list with
#   hit:   TRUE for every event whose value is unrealistic (NA values are never unrealistic)
#   marks: limit values to draw in the distribution plot (numbers and timestamps only)
#   label: short text describing the condition, for the logs
find_unrealistic <- function(x, kind, filter_con, filter_val, min_val, max_val) {
  xc <- comparable(x, kind)
  comparisons <- c("==", "!=", ">", ">=", "<", "<=")
  marks <- NULL
  notes <- NULL   # warnings for the logs (settings that may not do what the user intended)
  infos <- NULL   # plain information for the logs

  if (filter_con %in% c("%in%", "!%in%")) {
    if (is_empty_setting(filter_val)) {
      stop("Please enter one or more comma-separated values (setting 'Value(s)').", call. = FALSE)
    }
    entered <- split_values(filter_val)
    vals <- parse_values(entered, kind, "Value(s)")
    hit <- if (kind == "text") xc %in% vals else as.numeric(xc) %in% as.numeric(vals)
    if (filter_con == "!%in%") hit <- !hit
    notes <- c(notes, values_not_in_data(entered, vals, xc, kind))
    if (kind != "text") marks <- vals
    label <- paste0(if (filter_con == "%in%") "is one of: " else "is not one of: ",
                    paste(split_values(filter_val), collapse = ", "))

  } else if (filter_con %in% comparisons) {
    if (is_empty_setting(filter_val)) {
      stop("Please enter a value to compare with (setting 'Value(s)').", call. = FALSE)
    }
    if (kind == "text" && !(filter_con %in% c("==", "!="))) {
      stop(paste0("The condition '", filter_con, "' can only be used for numeric or timestamp ",
                  "attributes. For text attributes use '==', '!=', 'is one of', 'is not one of' ",
                  "or 'contains'."), call. = FALSE)
    }
    val <- parse_values(trimws(as.character(filter_val)), kind, "Value(s)")
    hit <- switch(filter_con,
                  "==" = xc == val, "!=" = xc != val,
                  ">"  = xc >  val, ">=" = xc >= val,
                  "<"  = xc <  val, "<=" = xc <= val)
    if (filter_con %in% c("==", "!=")) {
      notes <- c(notes, values_not_in_data(trimws(as.character(filter_val)), val, xc, kind))
    }
    if (kind != "text") marks <- val
    label <- paste(filter_con, trimws(as.character(filter_val)))

  } else if (filter_con == "contains") {
    if (kind != "text") {
      stop("The condition 'contains' can only be used for text attributes.", call. = FALSE)
    }
    if (is_empty_setting(filter_val)) {
      stop("Please enter the text to search for (setting 'Value(s)').", call. = FALSE)
    }
    txt <- trimws(as.character(filter_val))
    hit <- grepl(tolower(txt), tolower(xc), fixed = TRUE)
    label <- paste0("contains '", txt, "' (not case-sensitive)")

  } else if (filter_con == "range") {
    if (kind == "text") {
      stop(paste0("The condition 'is outside the accepted range' can only be used for numeric ",
                  "or timestamp attributes."), call. = FALSE)
    }
    if (is_empty_setting(min_val) && is_empty_setting(max_val)) {
      stop(paste0("Please enter a minimum and/or a maximum accepted value ",
                  "(settings 'Minimum accepted value' and 'Maximum accepted value')."), call. = FALSE)
    }
    hit <- rep(FALSE, length(xc))
    mn <- mx <- NULL
    if (!is_empty_setting(min_val)) {
      mn <- parse_values(trimws(as.character(min_val)), kind, "Minimum accepted value")
      hit <- hit | xc < mn
    }
    if (!is_empty_setting(max_val)) {
      mx <- parse_values(trimws(as.character(max_val)), kind, "Maximum accepted value")
      hit <- hit | xc > mx
    }
    if (!is.null(mn) && !is.null(mx) && mn > mx) {
      stop("The minimum accepted value is larger than the maximum accepted value.", call. = FALSE)
    }
    if (any(!is.na(xc))) {
      if (!is.null(mn) && mn <= min(xc, na.rm = TRUE)) {
        infos <- c(infos, paste0("The minimum accepted value (", trimws(as.character(min_val)),
                                 ") is not above any value in the data, so it has no effect."))
      }
      if (!is.null(mx) && mx >= max(xc, na.rm = TRUE)) {
        infos <- c(infos, paste0("The maximum accepted value (", trimws(as.character(max_val)),
                                 ") is not below any value in the data, so it has no effect."))
      }
    }
    marks <- c(mn, mx)
    label <- paste0("is outside the accepted range [",
                    if (is.null(mn)) "no minimum" else trimws(as.character(min_val)), ", ",
                    if (is.null(mx)) "no maximum" else trimws(as.character(max_val)), "]")

  } else {
    stop(paste0("Unknown condition '", filter_con, "'."), call. = FALSE)
  }

  hit[is.na(hit) | is.na(x)] <- FALSE
  list(hit = as.vector(hit), marks = marks, label = label, notes = notes, infos = infos)
}

# Warning text for entered values that do not occur in the data (or NULL)
values_not_in_data <- function(entered, vals, xc, kind) {
  present <- if (kind == "text") vals %in% xc else as.numeric(vals) %in% as.numeric(xc)
  if (all(present)) return(NULL)
  paste0("The value(s) '", paste(entered[!present], collapse = "', '"),
         "' do not occur in the data (see the summary of the attribute above; ",
         "text values must match exactly, including upper/lower case).")
}

# Log a short overview of the attribute, so the settings can be checked against the data
summarise_attribute <- function(x, kind, attr_name, unit_txt, max_shown = 20) {
  n_na <- sum(is.na(x))
  na_txt <- paste0(n_na, " NA of ", length(x), " values")
  if (n_na == length(x)) {
    logger.info(paste0("Attribute '", attr_name, "': all values are NA."))
    return(invisible(NULL))
  }
  if (kind == "number") {
    v <- as.numeric(x)
    logger.info(paste0("Attribute '", attr_name, "'", unit_txt, ": min ", format(min(v, na.rm = TRUE)),
                       ", median ", format(stats::median(v, na.rm = TRUE)),
                       ", max ", format(max(v, na.rm = TRUE)), "; ", na_txt, "."))
  } else if (kind == "time") {
    logger.info(paste0("Attribute '", attr_name, "': earliest ", value_as_text(min(x, na.rm = TRUE), kind),
                       ", latest ", value_as_text(max(x, na.rm = TRUE), kind), " (UTC); ", na_txt, "."))
  } else {
    counts <- sort(table(as.character(x)), decreasing = TRUE)
    shown <- utils::head(counts, max_shown)
    more <- length(counts) - length(shown)
    logger.info(paste0("Attribute '", attr_name, "' has ", length(counts), " different values: ",
                       paste0(names(shown), " (", shown, ")", collapse = ", "),
                       if (more > 0) paste0(" ... and ", more, " more values") else "",
                       "; ", na_txt, "."))
  }
}

# Value that replaces the unrealistic values, converted to the attribute's type.
# Returns a list with value and a label for the logs.
# setto: "NA", "mean", "median" or "value" (then the fixed value is taken from set_val)
replacement_value <- function(x, kind, setto, set_val, hit) {
  if (is_empty_setting(setto) || setto == "NA") {
    return(list(value = NA, label = "NA"))
  }
  if (!(setto %in% c("mean", "median", "value"))) {
    stop(paste0("Unknown option '", setto, "' for 'Adapt value to'."), call. = FALSE)
  }
  stat <- setto
  if (setto == "value") {
    if (is_empty_setting(set_val)) {
      stop("Please enter the fixed value that replaces the unrealistic values (setting 'Fixed value').", call. = FALSE)
    }
    s <- trimws(as.character(set_val))
  }

  if (stat %in% c("mean", "median")) {
    if (kind == "text") {
      stop("'mean' and 'median' can only be used for numeric or timestamp attributes.", call. = FALSE)
    }
    ok <- as.numeric(x[!hit & !is.na(x)])
    if (length(ok) == 0) {
      stop(paste0("There are no realistic values left to calculate the ", stat, " from."), call. = FALSE)
    }
    v <- if (stat == "mean") mean(ok) else stats::median(ok)
    if (kind == "time") v <- .POSIXct(v, tz = "UTC")
    # counts can only be whole numbers
    if (inherits(x, "units") && units::deparse_unit(x) == "count" && v %% 1 != 0) {
      logger.info(paste0("The attribute is a count, so the ", stat, " (", format(v), ") is rounded to ", round(v), "."))
      v <- round(v)
    }
  } else {
    v <- switch(kind,
                number = parse_numbers(s, "Fixed value"),
                time = parse_times(s, "Fixed value"),
                text = s)
  }

  # match the storage type of the attribute
  if (kind == "number") {
    if (inherits(x, "integer64") || is.integer(x)) {
      if (v %% 1 != 0) logger.warn(paste("The attribute stores whole numbers;", v, "is rounded to", round(v)))
      v <- round(v)
      v <- if (inherits(x, "integer64")) bit64::as.integer64(v) else as.integer(v)
    }
    if (inherits(x, "units")) units(v) <- units(x)
  } else if (kind == "time") {
    attr(v, "tzone") <- attr(x, "tzone")
  } else if (is.logical(x)) {
    v <- as.logical(s)
    if (is.na(v)) stop("The selected attribute is TRUE/FALSE, so the 'Fixed value' must be TRUE or FALSE.", call. = FALSE)
  }

  label <- if (stat %in% c("mean", "median")) {
    paste0("the ", stat, " of all other values (", value_as_text(v, kind), ")")
  } else {
    value_as_text(v, kind)
  }
  list(value = v, label = label)
}

# Replace the values at positions idx; factors get the new level added if needed
adapt_values <- function(x, idx, value) {
  if (is.factor(x) && !is.na(value) && !(as.character(value) %in% levels(x))) {
    levels(x) <- c(levels(x), as.character(value))
  }
  x[idx] <- value
  x
}

value_as_text <- function(v, kind) {
  if (length(v) == 0) return(character(0))
  if (kind == "time") return(format(v, "%Y-%m-%d %H:%M:%S", tz = "UTC"))
  if (inherits(v, "units")) {
    out <- paste(format(as.numeric(v)), units::deparse_unit(v))
    out[is.na(v)] <- NA
    return(out)
  }
  as.character(v)
}

# Name written the same way apart from case and separators (space, dot, hyphen, underscore)
normalise_name <- function(txt) gsub("[ ._-]+", "_", tolower(trimws(txt)))

# Find the event attribute meant by the user.
# 1. exact name -> use it
# 2. exactly one attribute that differs only in case or separators
#    (e.g. 'Ground Speed', 'ground.speed' for 'ground_speed') -> use it and warn in the logs
# 3. otherwise stop, suggesting only the most similar attribute names; if none is
#    similar, list the attributes that can be adapted
# choosable: event attributes that may be adapted (no timestamp or track ID column)
match_attribute <- function(name, event_attributes, choosable) {
  if (name %in% event_attributes) return(name)

  protected <- setdiff(event_attributes, choosable)
  same_protected <- protected[normalise_name(protected) == normalise_name(name)]
  if (length(same_protected) > 0) return(same_protected[1])  # stopped later with a clear message

  same <- choosable[normalise_name(choosable) == normalise_name(name)]
  if (length(same) == 1) {
    logger.warn(paste0("There is no event attribute '", name, "', so the attribute '", same,
                       "' (same name, written differently) is used. Please correct the setting ",
                       "'Data Attribute' to '", same, "'."))
    return(same)
  }

  norm_attrs <- normalise_name(choosable)
  norm_name <- normalise_name(name)
  dist <- as.vector(utils::adist(norm_name, norm_attrs))
  close <- choosable[dist <= max(2, ceiling(nchar(norm_name) / 3))]
  close <- close[order(dist[match(close, choosable)])]
  containing <- if (nchar(norm_name) >= 3) choosable[grepl(norm_name, norm_attrs, fixed = TRUE)] else character(0)
  suggestions <- utils::head(unique(c(same, close, containing)), 3)

  hint <- if (length(suggestions) > 0) {
    paste0("Did you mean: '", paste(suggestions, collapse = "', '"), "'?")
  } else {
    paste0("No similar attribute was found. Attributes that can be adapted: ",
           paste(choosable, collapse = ", "))
  }
  stop(paste0("The attribute '", name, "' is not an event attribute of the input data ",
              "(track attributes cannot be used). ", hint), call. = FALSE)
}

safe_file_name <- function(txt) gsub("[^A-Za-z0-9_.-]", "_", txt)

# Artefact: table of all adapted values
write_changes_csv <- function(data, attr_name, kind, hit, old, new) {
  changes <- data.frame(
    track_id = as.character(mt_track_id(data))[hit],
    timestamp = format(mt_time(data)[hit], "%Y-%m-%d %H:%M:%S", tz = "UTC"),
    attribute = rep(attr_name, sum(hit)),
    old_value = value_as_text(old[hit], kind),
    new_value = value_as_text(new[hit], kind)
  )
  utils::write.csv(changes, appArtifactPath("adapted_values.csv"), row.names = FALSE)
}

# One histogram panel: all values in grey, unrealistic values in red on top.
# v: numeric values (timestamps as days since 1970), bad: TRUE for unrealistic values
draw_histogram <- function(v, bad, breaks, kind, main, xlab, marks = NULL) {
  h <- graphics::hist(v, breaks = breaks, plot = FALSE)
  graphics::plot(h, col = "grey80", border = "white", main = main, xlab = xlab,
                 xaxt = if (kind == "time") "n" else "s", cex.main = 1)
  if (any(bad)) {
    graphics::plot(graphics::hist(v[bad], breaks = h$breaks, plot = FALSE),
                   col = "firebrick2", border = "white", add = TRUE)
  }
  if (kind == "time") {
    ticks <- pretty(.POSIXct(range(h$breaks) * 86400, tz = "UTC"))
    graphics::axis(1, at = as.numeric(ticks) / 86400, labels = format(ticks, "%Y-%m-%d", tz = "UTC"))
  }
  if (length(marks) > 0) graphics::abline(v = marks, col = "red", lwd = 2, lty = 2)
}

# Artefact: distribution of the original values,
# unrealistic (adapted) ones in red, limits as dashed lines.
plot_distribution <- function(old, kind, attr_name, unit_txt, marks, hit, label) {
  ok <- !is.na(old)
  if (!any(ok)) {
    logger.info("All values of the attribute are NA, so no distribution plot is made.")
    return(invisible(NULL))
  }
  # timestamps are plotted in days since 1970 (seconds can overflow inside hist())
  scale <- if (kind == "time") 86400 else 1
  v <- as.numeric(old[ok]) / scale
  bad <- hit[ok]
  marks <- as.numeric(marks) / scale
  xlab <- if (kind == "time") paste(attr_name, "(UTC)") else paste0(attr_name, unit_txt)
  n_bad <- sum(bad)

  file <- appArtifactPath(paste0(safe_file_name(attr_name), "_distribution.png"))
  grDevices::png(file, width = 1200, height = 800, res = 130)
  draw_histogram(v, bad, breaks = 50, kind, xlab = xlab, marks = marks,
                 main = paste("Distribution of", attr_name))
  graphics::mtext(paste0("Unrealistic when the value ", label), side = 3, line = 0.3, cex = 0.8)
  graphics::legend("topright", bg = "white", box.col = NA, fill = c("grey80", "firebrick2"), border = NA,
                   legend = c(paste("realistic:", sum(!bad)), paste("unrealistic (adapted):", n_bad)))
  grDevices::dev.off()
}

## ---------------------------------------------------------------------------
## Main function
## ---------------------------------------------------------------------------

rFunction <- function(data, attr = NULL, filter_con = "range", min_val = NULL, max_val = NULL,
                      filter_val = NULL, setto = "NA", set_val = NULL, add_flag = FALSE, ...) {

  if (is.null(data) || nrow(data) == 0) {
    logger.warn("The input data contain no locations, so there is nothing to adapt. Returning NULL.")
    return(NULL)
  }

  ## check the attribute
  if (is_empty_setting(attr)) {
    stop("Please enter the name of the event attribute to check (setting 'Data Attribute').", call. = FALSE)
  }
  event_attributes <- setdiff(names(data), base::attr(data, "sf_column"))
  choosable <- setdiff(event_attributes, c(mt_time_column(data), mt_track_id_column(data)))
  attr_name <- match_attribute(trimws(as.character(attr)), event_attributes, choosable)
  if (attr_name %in% c(mt_time_column(data), mt_track_id_column(data))) {
    stop(paste0("The attribute '", attr_name, "' holds the timestamps or track IDs of the data ",
                "and cannot be adapted."), call. = FALSE)
  }

  x <- data[[attr_name]]
  kind <- attribute_kind(x)
  if (kind == "unsupported") {
    stop(paste0("The attribute '", attr_name, "' is of type '", class(x)[1],
                "', which this App cannot handle. Supported are numbers, timestamps and text."),
         call. = FALSE)
  }
  unit_txt <- if (inherits(x, "units")) paste0(" [", units::deparse_unit(x), "]") else ""
  logger.info(paste0("Checking attribute '", attr_name, "' (", kind,
                     if (unit_txt != "") paste0(", unit:", unit_txt) else "", ")."))
  if (unit_txt != "") {
    logger.info(paste0("All values in the settings are read in the unit of the attribute:", unit_txt, "."))
  }
  summarise_attribute(x, kind, attr_name, unit_txt)

  ## find unrealistic values and the value that replaces them
  found <- find_unrealistic(x, kind, filter_con, filter_val, min_val, max_val)
  hit <- found$hit
  n_hit <- sum(hit)
  for (info in found$infos) logger.info(info)
  for (note in found$notes) logger.warn(note)
  n_values <- sum(!is.na(x))
  if (n_hit > 0 && n_hit == n_values) {
    logger.warn(paste0("ALL ", n_values, " values of '", attr_name, "' (apart from NA) are unrealistic ",
                       "with these settings. Please check the settings (unit, minimum/maximum, ",
                       "list of values)."))
  }
  replacement <- replacement_value(x, kind, setto, set_val, hit)

  ## adapt
  x_new <- x
  if (n_hit > 0) {
    x_new <- adapt_values(x, which(hit), replacement$value)
    data[[attr_name]] <- x_new
    logger.info(paste0(n_hit, " of ", length(x), " values of '", attr_name,
                       "' are unrealistic (value ", found$label, ") and are set to ",
                       replacement$label, ". The events themselves are kept."))
    per_track <- table(as.character(mt_track_id(data))[hit])
    logger.info(paste0("Adapted values per track: ",
                       paste0(names(per_track), ": ", per_track, collapse = "; ")))
  } else {
    logger.info(paste0("No value of '", attr_name, "' ", found$label,
                       ". No unrealistic values found; the data are returned unchanged."))
  }
  if (any(is.na(x))) logger.info("Values that were already NA are left as they are.")

  ## optional flag column
  if (isTRUE(add_flag)) {
    flag_name <- paste0(attr_name, "_adapted")
    if (flag_name %in% names(data) && is.logical(data[[flag_name]])) {
      data[[flag_name]] <- (data[[flag_name]] %in% TRUE) | hit
      logger.info(paste0("Column '", flag_name, "' already existed; newly adapted values are added to it."))
    } else {
      data[[flag_name]] <- hit
      logger.info(paste0("Column '", flag_name, "' was added: TRUE where the value was adapted."))
    }
  }

  ## artefacts
  write_changes_csv(data, attr_name, kind, hit, x, x_new)
  if (kind != "text") plot_distribution(x, kind, attr_name, unit_txt, found$marks, hit, found$label)

  return(data)
}
