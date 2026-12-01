# Synthetic Bidirectional Sync Report (100% synthetic test fixture)
library(rword)
library(ggplot2)

p_km <- ggplot(mtcars, aes(wt, mpg)) +
  geom_point() +
  ggplot2::labs(title = "KM Curve")

doc <- rword_new() |>
  rword_add_heading("Synthetic Phase III Interim Survival Report", level = 1L) |>
  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", 0.72), alias = "Primary HR") |>
  rword_add_plot("fig_km", p_km, width_in = 6.00, height_in = 4.00, dpi = 300) |>
  rword_add_bound_table("cohort_tbl", head(mtcars[, 1:3], 3))
