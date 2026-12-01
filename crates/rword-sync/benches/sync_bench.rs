#![deny(unsafe_code)]

use std::hint::black_box;

use criterion::{BatchSize, Criterion, criterion_group, criterion_main};
use rword_sync::{
    SyncEpochGuard, ViewerMutation, apply_viewer_mutation, diff_dirty_bindings, index_r_script,
};

const SAMPLE_SCRIPT: &str = r#"# Phase III Clinical Efficacy Report
library(rword)
library(ggplot2)

p_km <- ggplot(mtcars, aes(wt, mpg)) +
  geom_point() +
  theme_minimal()

p_forest <- ggplot(mtcars, aes(factor(cyl), mpg)) +
  geom_boxplot() +
  labs(title = "Old Forest Title", x = "Cylinder")

doc <- rword_new() |>
  rword_add_heading("Phase III Interim Survival Report", level = 1L) |>
  rword_add_paragraph("Medical writer narrative preserved across refreshes.") |>
  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", 0.72), alias = "Primary HR") |>
  rword_add_bound_stat("secondary_os", sprintf("OS = %.1f mo", 18.4), alias = "Secondary OS") |>
  rword_add_plot("fig_km", p_km, width_in = 6.00, height_in = 4.00, dpi = 300) |>
  rword_add_plot("fig_forest", p_forest, width_in = 6.50, height_in = 4.25, dpi = 300) |>
  rword_add_bound_table("cohort_tbl", head(mtcars[, 1:4], 5))
"#;

fn bench_sync_ast_parse_diff(c: &mut Criterion) {
    let edited_script = SAMPLE_SCRIPT.replace("width_in = 6.00", "width_in = 5.25");
    let mut ast_group = c.benchmark_group("sync_ast_parse_diff");
    ast_group.bench_function("index_r_script", |b| {
        b.iter(|| index_r_script("report.R", black_box(SAMPLE_SCRIPT), 0));
    });
    ast_group.bench_function("diff_dirty_bindings", |b| {
        b.iter(|| {
            diff_dirty_bindings(
                "report.R",
                black_box(SAMPLE_SCRIPT),
                black_box(&edited_script),
            )
        });
    });
    ast_group.finish();
}

fn bench_reverse_mutation(
    group: &mut criterion::BenchmarkGroup<'_, criterion::measurement::WallTime>,
    name: &str,
    mutation: &ViewerMutation,
) {
    group.bench_function(name, |b| {
        b.iter_batched(
            SyncEpochGuard::new,
            |mut guard| {
                apply_viewer_mutation(
                    "report.R",
                    black_box(SAMPLE_SCRIPT),
                    black_box(mutation),
                    None,
                    &mut guard,
                )
            },
            BatchSize::SmallInput,
        );
    });
}

fn bench_sync_reverse_patch(c: &mut Criterion) {
    let labs_append_mutation = ViewerMutation::UpdateGgplotLabs {
        binding_id: "fig_km".to_string(),
        title: Some("Kaplan-Meier Survival Curve".to_string()),
        subtitle: Some("Intent-to-Treat Population".to_string()),
        caption: Some("Data cutoff: 2026-12-01".to_string()),
        x: Some("Follow-up (Months)".to_string()),
        y: Some("Survival Probability".to_string()),
    };

    let labs_update_mutation = ViewerMutation::UpdateGgplotLabs {
        binding_id: "fig_forest".to_string(),
        title: Some("Updated Subgroup Forest Plot".to_string()),
        subtitle: Some("Sensitivity Analysis".to_string()),
        caption: None,
        x: None,
        y: Some("Miles per Gallon".to_string()),
    };

    let resize_mutation = ViewerMutation::ResizePlot {
        binding_id: "fig_km".to_string(),
        width_in: 5.5,
        height_in: 3.75,
    };

    let reorder_mutation = ViewerMutation::ReorderPipeStep {
        binding_id: "fig_km".to_string(),
        target_index: 1,
    };

    let mut patch_group = c.benchmark_group("sync_reverse_patch");
    bench_reverse_mutation(
        &mut patch_group,
        "patch_append_ggplot_labs",
        &labs_append_mutation,
    );
    bench_reverse_mutation(
        &mut patch_group,
        "patch_update_existing_ggplot_labs",
        &labs_update_mutation,
    );
    bench_reverse_mutation(&mut patch_group, "patch_resize_plot", &resize_mutation);
    bench_reverse_mutation(
        &mut patch_group,
        "patch_reorder_pipe_step",
        &reorder_mutation,
    );
    patch_group.finish();
}

criterion_group!(benches, bench_sync_ast_parse_diff, bench_sync_reverse_patch);
criterion_main!(benches);
