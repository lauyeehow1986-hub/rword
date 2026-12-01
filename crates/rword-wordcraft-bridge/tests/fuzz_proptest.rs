use std::io::{BufReader, Cursor, Read};

use proptest::prelude::*;
use rword_wordcraft_bridge::{
    BridgeError, ControlRequest, MAX_CONTROL_FRAME_BYTES, PulledSelection, PulledTable, PushEvent,
    WordCraftSession, parse_control_frame, read_control_frame,
};
use serde_json::json;

struct ChunkedOversizedStream {
    total_limit: usize,
    bytes_yielded: usize,
}

impl Read for ChunkedOversizedStream {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if self.bytes_yielded >= self.total_limit {
            return Ok(0);
        }
        let n = buf
            .len()
            .min(64 * 1024)
            .min(self.total_limit - self.bytes_yielded);
        buf[..n].fill(b'a');
        self.bytes_yielded += n;
        Ok(n)
    }
}

#[test]
fn rejects_oversized_control_frames_and_corrupt_utf8() {
    // 1. Direct frame validator rejects > 16 MiB
    let oversized = vec![b' '; MAX_CONTROL_FRAME_BYTES + 1];
    let err = parse_control_frame(&oversized).expect_err("must reject > 16 MiB frame");
    assert!(matches!(err, BridgeError::FrameTooLarge { .. }));

    // 2. Bounded NDJSON line reader rejects > 16 MiB even without trailing newline
    let mut reader = BufReader::new(Cursor::new(oversized));
    let err = read_control_frame(&mut reader).expect_err("must reject oversized stream");
    assert!(matches!(err, BridgeError::FrameTooLarge { .. }));

    // 3. Exact MAX_CONTROL_FRAME_BYTES valid JSON frame succeeds
    let prefix = br#"{"id":1,"ok":true,"pad":""#;
    let suffix = br#""}"#;
    let pad_len = MAX_CONTROL_FRAME_BYTES - prefix.len() - suffix.len() - 1;
    let mut exact = Vec::with_capacity(MAX_CONTROL_FRAME_BYTES);
    exact.extend_from_slice(prefix);
    exact.resize(prefix.len() + pad_len, b'a');
    exact.extend_from_slice(suffix);
    exact.push(b'\n');
    assert_eq!(exact.len(), MAX_CONTROL_FRAME_BYTES);

    let mut exact_reader = BufReader::new(Cursor::new(exact));
    let parsed = read_control_frame(&mut exact_reader).expect("exact boundary frame succeeds");
    assert_eq!(parsed["id"], 1);
    assert_eq!(parsed["ok"], true);

    // 4. Corrupt UTF-8 and malformed JSON return Err cleanly
    let invalid_utf8 = [0xff, 0xfe, b'\n'];
    assert!(parse_control_frame(&invalid_utf8).is_err());
    let mut utf8_reader = BufReader::new(Cursor::new(invalid_utf8));
    assert!(read_control_frame(&mut utf8_reader).is_err());

    assert!(matches!(
        parse_control_frame(br#"{"id": 1, "broken":"#),
        Err(BridgeError::Json(_))
    ));
}

#[test]
fn rejects_oversized_outgoing_session_frames_and_streaming_incoming_frames() {
    // Outgoing oversized ControlRequest rejected before network I/O
    let huge_str = "x".repeat(MAX_CONTROL_FRAME_BYTES);
    let mut offline_session = WordCraftSession::localhost(1, None);
    let err = offline_session
        .send(ControlRequest::new(
            1,
            "execute",
            json!({ "big": huge_str }),
        ))
        .expect_err("oversized outgoing request must fail");
    assert!(matches!(err, BridgeError::FrameTooLarge { .. }));

    let huge_json = format!("{{\"big\":\"{huge_str}\"}}");
    let err = offline_session
        .send_raw_json("execute", &huge_json)
        .expect_err("oversized send_raw_json must fail");
    assert!(matches!(err, BridgeError::FrameTooLarge { .. }));

    // Streaming incoming frame (> 16 MiB without newline) rejected cleanly without reading 32 MiB
    let stream = ChunkedOversizedStream {
        total_limit: MAX_CONTROL_FRAME_BYTES * 2,
        bytes_yielded: 0,
    };
    let mut reader = BufReader::new(stream);
    let err = read_control_frame(&mut reader)
        .expect_err("oversized streaming incoming frame must return Err");
    assert!(matches!(err, BridgeError::FrameTooLarge { .. }));
    assert!(
        reader.get_ref().bytes_yielded <= MAX_CONTROL_FRAME_BYTES + 64 * 1024,
        "reader consumed too many bytes: {}",
        reader.get_ref().bytes_yielded
    );
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(256))]

    #[test]
    fn frame_parser_never_panics_on_arbitrary_bytes(data in prop::collection::vec(any::<u8>(), 0..4096)) {
        if let Ok(val) = parse_control_frame(&data) {
            let _ = PulledSelection::from_response(val.clone());
            let _ = PulledTable::from_response(val.clone());
            let _ = serde_json::from_value::<PushEvent>(val.clone());
            let _ = serde_json::from_value::<ControlRequest>(val);
        }

        let mut reader = BufReader::new(Cursor::new(&data));
        let _ = read_control_frame(&mut reader);
    }

    #[test]
    fn valid_control_requests_and_events_roundtrip(
        id in any::<u64>(),
        method in "[a-zA-Z0-9_.-]{1,32}",
        key in prop::option::of("[a-zA-Z0-9_-]{1,24}"),
        text in ".*",
        binding_id in prop::option::of("[a-zA-Z0-9_-]{1,24}"),
    ) {
        let req = ControlRequest::new(id, method, json!({ "text": text }))
            .with_control_key(key);
        let mut encoded = serde_json::to_vec(&req).expect("serialize req");
        encoded.push(b'\n');

        let mut reader = BufReader::new(Cursor::new(&encoded));
        let val = read_control_frame(&mut reader).expect("read_control_frame");
        let decoded: ControlRequest = serde_json::from_value(val).expect("decode req");
        prop_assert_eq!(req, decoded);

        let evt = PushEvent::SelectionChanged { binding_id };
        let evt_bytes = serde_json::to_vec(&evt).expect("serialize evt");
        let evt_val = parse_control_frame(&evt_bytes).expect("parse evt");
        let decoded_evt: PushEvent = serde_json::from_value(evt_val).expect("decode evt");
        prop_assert_eq!(evt, decoded_evt);
    }
}
