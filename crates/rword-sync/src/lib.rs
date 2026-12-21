pub mod echo_guard;
pub mod error;
pub mod lens;
pub mod sourcemap;
pub mod watcher;

pub use echo_guard::{SyncEpochGuard, sha256_str};
pub use error::{SyncError, SyncResult};
pub use lens::{PatchOutcome, TextEdit, ViewerMutation, apply_viewer_mutation};
pub use sourcemap::{
    LensMutability, SourceMap, SourceMapEntry, classify_call_mutability, diff_dirty_bindings,
    index_r_script,
};
pub use watcher::{FileChangeEvent, ScriptWatcher};

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::Path;

    const SAMPLE_SCRIPT: &str = r#"# Quarterly Survival Report
library(rword)
library(ggplot2)

p_km <- ggplot(mtcars, aes(wt, mpg)) + geom_point()

doc <- rword_new() |>
  rword_add_heading("Phase III Interim Report", level = 1L) |>
  rword_add_bound_stat("primary_hr", sprintf("HR = %.2f", 0.72), alias = "Primary HR") |>
  rword_add_plot("fig_km", p_km, width_in = 6.00, height_in = 4.00, dpi = 300) |>
  rword_add_bound_table("cohort_tbl", head(mtcars[, 1:3], 3))
"#;

    #[test]
    fn indexes_all_syncable_r_bindings_and_mutability_classes() {
        let sm = index_r_script("report.R", SAMPLE_SCRIPT, 0).expect("index");
        assert_eq!(sm.entries.len(), 4);
        assert_eq!(sm.entries[0].call_name, "rword_add_heading");
        assert_eq!(sm.entries[0].mutability, LensMutability::LiteralEditable);
        assert_eq!(sm.entries[1].binding_id, "primary_hr");
        assert_eq!(sm.entries[1].mutability, LensMutability::ComputedLocked);
        assert_eq!(sm.entries[2].binding_id, "fig_km");
        assert_eq!(sm.entries[2].mutability, LensMutability::PresentationOnly);
        assert_eq!(sm.entries[3].binding_id, "cohort_tbl");
        assert_eq!(sm.entries[3].mutability, LensMutability::PresentationOnly);
    }

    #[test]
    fn forward_diff_flags_only_modified_binding() {
        let edited = SAMPLE_SCRIPT.replace("width_in = 6.00", "width_in = 5.25");
        let dirty = diff_dirty_bindings("report.R", SAMPLE_SCRIPT, &edited).expect("diff");
        assert_eq!(dirty, vec!["fig_km".to_string()]);
    }

    #[test]
    fn reverse_patch_resizes_plot_and_suppresses_echo_loop() {
        let mut guard = SyncEpochGuard::new();
        let outcome = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::ResizePlot {
                binding_id: "fig_km".to_string(),
                width_in: 5.5,
                height_in: 3.75,
            },
            None,
            &mut guard,
        )
        .expect("patch");

        match outcome {
            PatchOutcome::Applied {
                new_source,
                new_epoch,
                ..
            } => {
                assert_eq!(new_epoch, 1);
                assert!(new_source.contains("width_in = 5.50"));
                assert!(new_source.contains("height_in = 3.75"));
                assert!(new_source.contains("# Quarterly Survival Report"));

                // Echo-guard suppresses our own reverse write once, then lets user edits pass
                assert!(guard.should_ignore_disk_event(Path::new("report.R"), &new_source));
                assert!(!guard.should_ignore_disk_event(Path::new("report.R"), &new_source));
            }
            other => panic!("expected Applied, got {other:?}"),
        }
    }

    #[test]
    fn reverse_patch_refuses_to_hardcode_computed_locked_stat() {
        let mut guard = SyncEpochGuard::new();
        let outcome = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::EditComputedValue {
                binding_id: "primary_hr".to_string(),
                proposed_text: "HR = 0.50".to_string(),
                author: "Dr. Lim".to_string(),
            },
            None,
            &mut guard,
        )
        .expect("locked check");

        match outcome {
            PatchOutcome::LockedReviewNote {
                binding_id,
                suggested_comment,
                ..
            } => {
                assert_eq!(binding_id, "primary_hr");
                assert!(suggested_comment.contains("HR = 0.50"));
            }
            other => panic!("expected LockedReviewNote, got {other:?}"),
        }
    }

    #[test]
    fn reverse_patch_updates_ggplot_labs_on_assigned_and_existing_labs() {
        let mut guard = SyncEpochGuard::new();
        // Case 1a: assigned `p_km <- ggplot(...) + geom_point()` without existing labs()
        let outcome = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::UpdateGgplotLabs {
                binding_id: "fig_km".to_string(),
                title: Some("Kaplan-Meier Survival".to_string()),
                subtitle: None,
                caption: Some("Data cutoff: 2026".to_string()),
                x: Some("Months".to_string()),
                y: None,
            },
            None,
            &mut guard,
        )
        .expect("append ggplot2::labs");

        let patched_src = match outcome {
            PatchOutcome::Applied {
                new_source,
                mutability,
                ..
            } => {
                assert_eq!(mutability, LensMutability::PresentationOnly);
                assert!(new_source.contains(
                    r#"p_km <- ggplot(mtcars, aes(wt, mpg)) + geom_point() + ggplot2::labs(title = "Kaplan-Meier Survival", caption = "Data cutoff: 2026", x = "Months")"#
                ));
                new_source
            }
            other => panic!("expected Applied, got {other:?}"),
        };

        // Case 1b: update existing labs(title = "Old", ...) in place
        let with_old_labs = patched_src.replace(
            r#"ggplot2::labs(title = "Kaplan-Meier Survival", caption = "Data cutoff: 2026", x = "Months")"#,
            r#"labs(title = "Old", x = "Weight")"#,
        );
        let outcome2 = apply_viewer_mutation(
            "report.R",
            &with_old_labs,
            &ViewerMutation::UpdateGgplotLabs {
                binding_id: "fig_km".to_string(),
                title: Some("Updated KM Title".to_string()),
                subtitle: Some("ITT Population".to_string()),
                caption: None,
                x: None,
                y: Some("Survival Probability".to_string()),
            },
            None,
            &mut guard,
        )
        .expect("update existing labs");

        match outcome2 {
            PatchOutcome::Applied { new_source, .. } => {
                assert!(new_source.contains(
                    r#"labs(title = "Updated KM Title", x = "Weight", subtitle = "ITT Population", y = "Survival Probability")"#
                ));
            }
            other => panic!("expected Applied, got {other:?}"),
        }
    }

    #[test]
    fn reverse_patch_reorders_pipe_steps_and_detects_stale_hash_conflict() {
        let mut guard = SyncEpochGuard::new();
        let sm = index_r_script("report.R", SAMPLE_SCRIPT, 0).expect("index");
        let fig_hash = sm
            .entries
            .iter()
            .find(|e| e.binding_id == "fig_km")
            .expect("fig_km")
            .expr_sha256
            .clone();

        // Swap fig_km (step 3) up to step 1 (right after rword_new())
        let outcome = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::ReorderPipeStep {
                binding_id: "fig_km".to_string(),
                target_index: 0, // clamped to 1 so root constructor stays at index 0
            },
            Some(&fig_hash),
            &mut guard,
        )
        .expect("reorder pipe step");

        match outcome {
            PatchOutcome::Applied {
                new_source,
                mutability,
                ..
            } => {
                assert_eq!(mutability, LensMutability::Structural);
                let plot_pos = new_source.find("rword_add_plot(\"fig_km\"").expect("plot");
                let head_pos = new_source
                    .find("rword_add_heading(\"Phase III Interim Report\"")
                    .expect("heading");
                let root_pos = new_source.find("rword_new()").expect("root");
                assert!(root_pos < plot_pos && plot_pos < head_pos);
                assert!(guard.should_ignore_disk_event(Path::new("report.R"), &new_source));
            }
            other => panic!("expected Applied, got {other:?}"),
        }

        // Stale expected_expr_hash produces Conflict
        let conflict = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::ReorderPipeStep {
                binding_id: "fig_km".to_string(),
                target_index: 1,
            },
            Some("deadbeef_stale_hash"),
            &mut guard,
        )
        .expect("conflict check");

        match conflict {
            PatchOutcome::Conflict {
                binding_id,
                expected_hash,
                actual_hash,
            } => {
                assert_eq!(binding_id, "fig_km");
                assert_eq!(expected_hash, "deadbeef_stale_hash");
                assert_eq!(actual_hash, fig_hash);
            }
            other => panic!("expected Conflict, got {other:?}"),
        }
    }

    #[test]
    fn reverse_patch_deletes_literal_step_and_blocks_computed_locked_deletion() {
        let mut guard = SyncEpochGuard::new();

        // Deleting a LiteralEditable step succeeds with Structural mutability
        let outcome = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::DeletePipeStep {
                binding_id: "rword_add_heading_1".to_string(),
            },
            None,
            &mut guard,
        )
        .expect("delete literal step");

        match outcome {
            PatchOutcome::Applied {
                new_source,
                mutability,
                ..
            } => {
                assert_eq!(mutability, LensMutability::Structural);
                assert!(!new_source.contains("rword_add_heading"));
                assert!(new_source.contains("rword_new() |>"));
                assert!(new_source.contains("rword_add_bound_stat(\"primary_hr\""));
            }
            other => panic!("expected Applied, got {other:?}"),
        }

        // Deleting a ComputedLocked step MUST return LockedReviewNote
        let locked = apply_viewer_mutation(
            "report.R",
            SAMPLE_SCRIPT,
            &ViewerMutation::DeletePipeStep {
                binding_id: "primary_hr".to_string(),
            },
            None,
            &mut guard,
        )
        .expect("locked delete");

        assert!(matches!(locked, PatchOutcome::LockedReviewNote { .. }));
    }

    #[test]
    fn reverse_lens_handles_unclosed_utf8_call_without_panicking() {
        const FUZZ_CRASH: &[u8] = &[
            89, 48, 114, 119, 111, 114, 100, 95, 97, 100, 100, 95, 112, 50, 45, 114, 119, 111, 114,
            100, 95, 115, 101, 110, 100, 95, 112, 108, 111, 116, 40, 100, 95, 116, 97, 98, 108,
            101, 101, 101, 101, 101, 101, 101, 112, 112, 112, 112, 0, 112, 40, 41, 112, 112, 113,
            0, 0, 112, 0, 112, 40, 112, 112, 52, 41, 112, 112, 0, 112, 0, 112, 40, 112, 112, 48,
            41, 112, 112, 16, 43, 12, 29, 0, 0, 216, 165,
        ];
        let fuzz_src = std::str::from_utf8(FUZZ_CRASH).expect("valid utf-8 fuzz input");
        let explicit_src = "rword_add_plot(\"fig_km\", p_kmإ";

        for src in [fuzz_src, explicit_src] {
            let mut guard = SyncEpochGuard::new();
            let Ok(sm) = index_r_script("fuzz.R", src, 0) else {
                continue;
            };
            for entry in &sm.entries {
                let id = entry.binding_id.clone();
                let _ = apply_viewer_mutation(
                    "fuzz.R",
                    src,
                    &ViewerMutation::ResizePlot {
                        binding_id: id.clone(),
                        width_in: 5.5,
                        height_in: 4.0,
                    },
                    None,
                    &mut guard,
                );
                let _ = apply_viewer_mutation(
                    "fuzz.R",
                    src,
                    &ViewerMutation::EditLiteralText {
                        binding_id: id.clone(),
                        new_text: "Updated".to_string(),
                        bold: Some(true),
                        italic: None,
                    },
                    None,
                    &mut guard,
                );
                let _ = apply_viewer_mutation(
                    "fuzz.R",
                    src,
                    &ViewerMutation::UpdateGgplotLabs {
                        binding_id: id.clone(),
                        title: Some("Title".to_string()),
                        subtitle: None,
                        caption: None,
                        x: Some("X".to_string()),
                        y: None,
                    },
                    None,
                    &mut guard,
                );
                let _ = apply_viewer_mutation(
                    "fuzz.R",
                    src,
                    &ViewerMutation::ReorderPipeStep {
                        binding_id: id.clone(),
                        target_index: 1,
                    },
                    None,
                    &mut guard,
                );
                let _ = apply_viewer_mutation(
                    "fuzz.R",
                    src,
                    &ViewerMutation::DeletePipeStep { binding_id: id },
                    None,
                    &mut guard,
                );
            }
        }
    }
}
