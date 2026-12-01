#![no_main]

use libfuzzer_sys::fuzz_target;
use rword_sync::{SyncEpochGuard, ViewerMutation, apply_viewer_mutation, diff_dirty_bindings, index_r_script};

fuzz_target!(|data: &[u8]| {
    let Ok(src) = std::str::from_utf8(data) else {
        return;
    };

    let _ = diff_dirty_bindings("fuzz.R", src, src);

    let mut guard = SyncEpochGuard::new();
    if let Ok(sm) = index_r_script("fuzz.R", src, 0) {
        for entry in sm.entries.iter().take(3) {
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

    let _ = apply_viewer_mutation(
        "fuzz.R",
        src,
        &ViewerMutation::EditComputedValue {
            binding_id: "b1".to_string(),
            proposed_text: "0.5".to_string(),
            author: "fuzzer".to_string(),
        },
        None,
        &mut guard,
    );
});
