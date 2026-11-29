# Writes a minimal bookdown project + _targets.R into the current directory.
# `chapter` is the code of the single chunk in report/chapter1.Rmd.
local_bookdown_pipeline <- function(chapter, track_functions = TRUE) {
  fs::dir_create("report")
  writeLines('book_filename: "report"', "report/_bookdown.yml")
  writeLines(
    c("---", "title: test", "site: bookdown::bookdown_site", "---", "", "# Intro"),
    "report/index.Rmd"
  )
  writeLines(
    c("# Chapter 1", "", "```{r}", chapter, "```"),
    "report/chapter1.Rmd"
  )
  writeLines(
    c(
      "my_cool_plot <- function(x) helper(x)",
      "helper <- function(x) nrow(x)",
      "list(",
      "  targets::tar_target(data, mtcars),",
      sprintf(
        "  flowme::tar_bookdown('report', output_format = 'bookdown::gitbook', track_functions = %s)",
        track_functions
      ),
      ")"
    ),
    "_targets.R"
  )
}

edges_to <- function(target) {
  edges <- targets::tar_network(targets_only = FALSE, callr_function = NULL)$edges
  sort(edges$from[edges$to == target])
}

targets::tar_test("rmd_deps() finds tar_read deps and global symbols", {
  writeLines(
    c(
      "```{r}", "d <- tar_read(data)", "p <- my_cool_plot(d)", "p", "```",
      "```{r eval=FALSE}", "not_run(d)", "```"
    ),
    "x.Rmd"
  )
  deps <- rmd_deps("x.Rmd")
  expect_true(all(c("data", "my_cool_plot") %in% deps))
  expect_false(any(c("p", "d", "not_run") %in% deps)) # locals, eval = FALSE
  expect_equal(rmd_deps("x.Rmd", track_functions = FALSE), "data")
})

targets::tar_test("chapter targets depend on functions called in the Rmd", {
  local_bookdown_pipeline("my_cool_plot(targets::tar_read(data, store = '../_targets'))")
  expect_setequal(edges_to("report.chapter1.Rmd"), c("data", "my_cool_plot"))
})

targets::tar_test("track_functions = FALSE keeps tar_read deps only", {
  local_bookdown_pipeline(
    "my_cool_plot(targets::tar_read(data, store = '../_targets'))",
    track_functions = FALSE
  )
  expect_equal(edges_to("report.chapter1.Rmd"), "data")
})

targets::tar_test("editing a function called in an Rmd outdates chapter and book", {
  skip_on_cran()
  skip_if_not(rmarkdown::pandoc_available())
  local_bookdown_pipeline("my_cool_plot(targets::tar_read(data, store = '../_targets'))")
  # bookdown renders in a frame whose lookup ends in the global env (in real
  # projects, functions get there via tar_source()/.Rprofile), so evaluate
  # _targets.R there too, and clean up afterwards
  withr::defer(rm(list = c("my_cool_plot", "helper"), envir = globalenv()))
  make <- function() targets::tar_make(
    callr_function = NULL, envir = globalenv(), reporter = "silent"
  )
  outdated <- function() targets::tar_outdated(
    callr_function = NULL, envir = globalenv()
  )
  make()
  expect_length(outdated(), 0)

  # change a function called indirectly (my_cool_plot -> helper)
  lines <- readLines("_targets.R")
  lines[2] <- "helper <- function(x) ncol(x)"
  writeLines(lines, "_targets.R")
  expect_true(all(c("report.chapter1.Rmd", "report") %in% outdated()))
})
