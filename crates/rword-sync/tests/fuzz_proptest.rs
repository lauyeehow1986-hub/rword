use proptest::prelude::*;
use rword_sync::{
    SyncEpochGuard, ViewerMutation, apply_viewer_mutation, diff_dirty_bindings, index_r_script,
};

const REALISTIC_R_SCRIPT: &str = r#"# Survival Analysis Report
library(rword)
library(ggplot2)

p_km <- ggplot(mtcars, aes(wt, mpg)) + geom_point()

doc <- rword_new() |>
  rword_add_heading("Phase III Interim Report", level = 1L) |>
  rword_add_paragraph("Body prose with α = 0.05 and β = 0.20.") |>
  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", 0.72), alias = "Primary HR") |>
  rword_add_plot("fig_km", p_km, width_in = 6.00, height_in = 4.00, dpi = 300) |>
  rword_add_bound_table("cohort_tbl", head(mtcars[, 1:3], 3))
"#;

#[test]
fn truncated_and_malformed_r_scripts_never_panic() {
    let cases = [
        "",
        "   \n\t  ",
        "doc <- rword_new() |>",
        "doc <- rword_new() %>% rword_add_plot(\"fig_km\",",
        "rword_add_plot(\"fig\", ggplot(mtcars",
        "p <- (((ggplot(mtcars)))) ; rword_add_plot(\"fig\", p)",
        "rword_add_heading(\"unclosed string, level = 1L)",
        "# UTF-8 prefix: αβγ 中文 🚀\ndoc <- rword_new() |>\n  rword_add_heading(\"Title\", level = 1L)\n",
    ];

    let mut guard = SyncEpochGuard::new();
    for src in cases {
        let _ = diff_dirty_bindings("case.R", src, REALISTIC_R_SCRIPT);
        if let Ok(sm) = index_r_script("case.R", src, 0) {
            for entry in &sm.entries {
                let id = entry.binding_id.clone();
                let _ = apply_viewer_mutation(
                    "case.R",
                    src,
                    &ViewerMutation::EditLiteralText {
                        binding_id: id.clone(),
                        new_text: "Updated αβγ".to_string(),
                        bold: Some(true),
                        italic: None,
                    },
                    None,
                    &mut guard,
                );
                let _ = apply_viewer_mutation(
                    "case.R",
                    src,
                    &ViewerMutation::ResizePlot {
                        binding_id: id,
                        width_in: 5.0,
                        height_in: 3.5,
                    },
                    None,
                    &mut guard,
                );
            }
        }
    }
}

#[test]
fn utf8_prefix_edit_preserves_char_boundaries() {
    let src = "# Comment with αβγ 中文 🚀\ndoc <- rword_new() |>\n  rword_add_heading(\"Old Title\", level = 1L)\n";
    let mut guard = SyncEpochGuard::new();
    let outcome = apply_viewer_mutation(
        "utf8.R",
        src,
        &ViewerMutation::EditLiteralText {
            binding_id: "rword_add_heading_1".to_string(),
            new_text: "New Title δ".to_string(),
            bold: Some(true),
            italic: Some(false),
        },
        None,
        &mut guard,
    )
    .expect("apply utf8 edit");

    match outcome {
        rword_sync::PatchOutcome::Applied { new_source, .. } => {
            assert!(new_source.contains("New Title δ"));
            assert!(new_source.contains("bold = TRUE"));
            assert!(new_source.contains("italic = FALSE"));
            assert!(new_source.contains("# Comment with αβγ 中文 🚀"));
        }
        other => panic!("expected Applied, got {other:?}"),
    }
}

fn exercise_all_mutations(src: &str) {
    let _ = diff_dirty_bindings("prop.R", src, src);
    let mut guard = SyncEpochGuard::new();
    if let Ok(sm) = index_r_script("prop.R", src, 0) {
        for entry in sm.entries.iter().take(4) {
            let id = entry.binding_id.clone();
            let mutations = [
                ViewerMutation::ResizePlot {
                    binding_id: id.clone(),
                    width_in: 4.5,
                    height_in: 3.25,
                },
                ViewerMutation::UpdatePlotLabel {
                    binding_id: id.clone(),
                    arg_name: "alias".to_string(),
                    new_text: "Fuzz Label".to_string(),
                },
                ViewerMutation::UpdateGgplotLabs {
                    binding_id: id.clone(),
                    title: Some("T".to_string()),
                    subtitle: None,
                    caption: Some("C".to_string()),
                    x: Some("X".to_string()),
                    y: None,
                },
                ViewerMutation::EditLiteralText {
                    binding_id: id.clone(),
                    new_text: "Prose".to_string(),
                    bold: Some(true),
                    italic: Some(false),
                },
                ViewerMutation::UpdateTableStyle {
                    binding_id: id.clone(),
                    style: Some("Grid".to_string()),
                    na_string: Some("NA".to_string()),
                },
                ViewerMutation::ReorderPipeStep {
                    binding_id: id.clone(),
                    target_index: 1,
                },
                ViewerMutation::DeletePipeStep {
                    binding_id: id.clone(),
                },
                ViewerMutation::EditComputedValue {
                    binding_id: id,
                    proposed_text: "0.50".to_string(),
                    author: "Reviewer".to_string(),
                },
            ];
            for m in &mutations {
                let _ = apply_viewer_mutation("prop.R", src, m, None, &mut guard);
            }
        }
    }
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(128))]

    #[test]
    fn r_ast_reverse_lens_never_panics_on_arbitrary_strings(src in ".*") {
        exercise_all_mutations(&src);
    }

    #[test]
    fn r_ast_reverse_lens_never_panics_on_truncated_or_spliced_r_scripts(
        cut_a in 0usize..=REALISTIC_R_SCRIPT.len(),
        cut_b in 0usize..=REALISTIC_R_SCRIPT.len(),
        noise in "[a-zA-Z0-9_ ()|%>%+=\"',.\n#-]{0,64}",
    ) {
        let mut chars_a = cut_a.min(REALISTIC_R_SCRIPT.len());
        while !REALISTIC_R_SCRIPT.is_char_boundary(chars_a) {
            chars_a -= 1;
        }
        let mut chars_b = cut_b.min(REALISTIC_R_SCRIPT.len());
        while !REALISTIC_R_SCRIPT.is_char_boundary(chars_b) {
            chars_b -= 1;
        }
        let (lo, hi) = if chars_a <= chars_b {
            (chars_a, chars_b)
        } else {
            (chars_b, chars_a)
        };
        let mut mutated = String::new();
        mutated.push_str(&REALISTIC_R_SCRIPT[..lo]);
        mutated.push_str(&noise);
        mutated.push_str(&REALISTIC_R_SCRIPT[hi..]);
        exercise_all_mutations(&mutated);
    }
}
