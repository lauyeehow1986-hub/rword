#![no_main]

use std::io::{BufReader, Cursor};

use libfuzzer_sys::fuzz_target;
use rword_wordcraft_bridge::{
    ControlRequest, PulledSelection, PulledTable, PushEvent, parse_control_frame,
    read_control_frame,
};

fuzz_target!(|data: &[u8]| {
    if let Ok(val) = parse_control_frame(data) {
        let _ = PulledSelection::from_response(val.clone());
        let _ = PulledTable::from_response(val.clone());
        let _ = serde_json::from_value::<PushEvent>(val.clone());
        let _ = serde_json::from_value::<ControlRequest>(val);
    }

    let mut reader = BufReader::new(Cursor::new(data));
    let _ = read_control_frame(&mut reader);

    if let Ok(text) = std::str::from_utf8(data) {
        let _ = serde_json::from_str::<ControlRequest>(text);
        let _ = serde_json::from_str::<PushEvent>(text);
    }
});
