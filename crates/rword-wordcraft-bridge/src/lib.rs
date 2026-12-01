pub mod cli;
pub mod protocol;

use std::io::{BufRead, BufReader, Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;
use std::time::Duration;

use serde_json::Value;
use thiserror::Error;

pub use cli::{ExportFormat, PdfProfile, WordCraftCli};
pub use protocol::{BatchBuilder, ControlRequest, PulledSelection, PulledTable, PushEvent};

/// Maximum size of a single NDJSON control-channel frame (16 MiB).
pub const MAX_CONTROL_FRAME_BYTES: usize = 16 * 1024 * 1024;

#[derive(Debug, Error)]
pub enum BridgeError {
    #[error("I/O error communicating with `WordCraft` control channel: {0}")]
    Io(#[from] std::io::Error),

    #[error("JSON codec error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("`WordCraft` control channel closed unexpectedly")]
    Disconnected,

    #[error("`WordCraft` control frame ({bytes} bytes) exceeds maximum of {max_bytes} bytes")]
    FrameTooLarge { bytes: usize, max_bytes: usize },

    #[error("`WordCraft` CLI binary not found: {0}")]
    CliNotFound(String),

    #[error("`WordCraft` CLI failed (exit code {code:?}): {stderr}")]
    CliFailed { code: Option<i32>, stderr: String },
}

pub type BridgeResult<T> = Result<T, BridgeError>;

/// Read a single bounded NDJSON frame line from `reader`, rejecting frames exceeding `max_bytes`.
pub fn read_bounded_control_line<R: BufRead>(
    reader: &mut R,
    max_bytes: usize,
) -> BridgeResult<String> {
    let cap = u64::try_from(max_bytes)
        .unwrap_or(u64::MAX)
        .saturating_add(1);
    let mut raw = Vec::new();
    let n = reader.take(cap).read_until(b'\n', &mut raw)?;
    if n == 0 {
        return Err(BridgeError::Disconnected);
    }
    if raw.len() > max_bytes {
        return Err(BridgeError::FrameTooLarge {
            bytes: raw.len(),
            max_bytes,
        });
    }
    String::from_utf8(raw).map_err(|e| {
        BridgeError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("invalid UTF-8 in control frame: {e}"),
        ))
    })
}

/// Validate size and UTF-8 encoding of a raw control-channel frame and parse its JSON payload.
pub fn parse_control_frame(frame: &[u8]) -> BridgeResult<Value> {
    if frame.len() > MAX_CONTROL_FRAME_BYTES {
        return Err(BridgeError::FrameTooLarge {
            bytes: frame.len(),
            max_bytes: MAX_CONTROL_FRAME_BYTES,
        });
    }
    let text = std::str::from_utf8(frame).map_err(|e| {
        BridgeError::Io(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("invalid UTF-8 in control frame: {e}"),
        ))
    })?;
    Ok(serde_json::from_str(text.trim())?)
}

/// Read and parse one bounded NDJSON control-channel frame from `reader`.
pub fn read_control_frame<R: BufRead>(reader: &mut R) -> BridgeResult<Value> {
    let line = read_bounded_control_line(reader, MAX_CONTROL_FRAME_BYTES)?;
    parse_control_frame(line.as_bytes())
}

/// Exponential backoff configuration for reconnecting a `WordCraftSession`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReconnectPolicy {
    pub max_attempts: u32,
    pub initial_backoff: Duration,
    pub max_backoff: Duration,
}

impl Default for ReconnectPolicy {
    fn default() -> Self {
        Self {
            max_attempts: 4,
            initial_backoff: Duration::from_millis(50),
            max_backoff: Duration::from_millis(1000),
        }
    }
}

impl ReconnectPolicy {
    /// Compute the exponential backoff delay (`initial_backoff * 2^attempt`) capped at `max_backoff`.
    #[must_use]
    pub fn backoff_for_attempt(&self, attempt: u32) -> Duration {
        let shift = attempt.min(30);
        let factor = 1u32 << shift;
        self.initial_backoff
            .saturating_mul(factor)
            .min(self.max_backoff)
    }
}

/// Persistent pooled NDJSON TCP session to a running `WordCraft` instance (`--control <PORT>`).
/// Reuses one TCP socket across commands and reconnects automatically with exponential backoff.
pub struct WordCraftSession {
    addr: SocketAddr,
    timeout: Duration,
    control_key: Option<String>,
    reconnect_policy: ReconnectPolicy,
    next_id: AtomicU64,
    stream: Option<TcpStream>,
}

impl WordCraftSession {
    #[must_use]
    pub fn localhost(port: u16, control_key: Option<String>) -> Self {
        Self {
            addr: SocketAddr::from(([127, 0, 0, 1], port)),
            timeout: Duration::from_secs(10),
            control_key,
            reconnect_policy: ReconnectPolicy::default(),
            next_id: AtomicU64::new(1),
            stream: None,
        }
    }

    #[must_use]
    pub const fn with_timeout(mut self, timeout: Duration) -> Self {
        self.timeout = timeout;
        self
    }

    #[must_use]
    pub const fn with_reconnect_policy(mut self, policy: ReconnectPolicy) -> Self {
        self.reconnect_policy = policy;
        self
    }

    fn next_request_id(&self) -> u64 {
        self.next_id.fetch_add(1, Ordering::Relaxed)
    }

    fn ensure_connected(&mut self) -> BridgeResult<&mut TcpStream> {
        if self.stream.is_none() {
            let s = TcpStream::connect_timeout(&self.addr, self.timeout)?;
            s.set_nodelay(true)?;
            s.set_read_timeout(Some(self.timeout))?;
            s.set_write_timeout(Some(self.timeout))?;
            self.stream = Some(s);
        }
        self.stream.as_mut().ok_or(BridgeError::Disconnected)
    }

    pub fn send(&mut self, mut req: ControlRequest) -> BridgeResult<Value> {
        if req.control_key.is_none() {
            req.control_key.clone_from(&self.control_key);
        }
        if req.wordcraft_control_key.is_none() {
            req.wordcraft_control_key.clone_from(&req.control_key);
        }
        let mut payload = serde_json::to_string(&req)?;
        payload.push('\n');
        if payload.len() > MAX_CONTROL_FRAME_BYTES {
            return Err(BridgeError::FrameTooLarge {
                bytes: payload.len(),
                max_bytes: MAX_CONTROL_FRAME_BYTES,
            });
        }

        let attempts = self.reconnect_policy.max_attempts.max(1);
        for attempt in 0..attempts {
            let result = (|| -> BridgeResult<Value> {
                let stream = self.ensure_connected()?;
                stream.write_all(payload.as_bytes())?;
                stream.flush()?;

                let mut reader = BufReader::new(stream.try_clone()?);
                read_control_frame(&mut reader)
            })();

            match result {
                Ok(val) => return Ok(val),
                Err(BridgeError::Io(_) | BridgeError::Disconnected) if attempt + 1 < attempts => {
                    self.stream = None;
                    let backoff = self.reconnect_policy.backoff_for_attempt(attempt);
                    if !backoff.is_zero() {
                        thread::sleep(backoff);
                    }
                }
                Err(e) => {
                    self.stream = None;
                    return Err(e);
                }
            }
        }
        Err(BridgeError::Disconnected)
    }

    pub fn send_raw_json(&mut self, method: &str, params_json: &str) -> BridgeResult<String> {
        if params_json.len() > MAX_CONTROL_FRAME_BYTES {
            return Err(BridgeError::FrameTooLarge {
                bytes: params_json.len(),
                max_bytes: MAX_CONTROL_FRAME_BYTES,
            });
        }
        let params: Value = if params_json.trim().is_empty() {
            Value::Object(serde_json::Map::new())
        } else {
            serde_json::from_str(params_json)?
        };
        let id = self.next_request_id();
        let req = ControlRequest::new(id, method, params);
        let resp = self.send(req)?;
        Ok(serde_json::to_string(&resp)?)
    }

    pub fn heartbeat(&mut self) -> BridgeResult<bool> {
        let id = self.next_request_id();
        let resp = self.send(ControlRequest::heartbeat(id))?;
        Ok(resp
            .get("ok")
            .and_then(Value::as_bool)
            .unwrap_or_else(|| resp.get("error").is_none()))
    }

    pub fn send_batch(&mut self, commands: &[Value]) -> BridgeResult<Value> {
        let id = self.next_request_id();
        self.send(ControlRequest::atomic_batch(id, commands))
    }

    pub fn pull_selection(&mut self) -> BridgeResult<Value> {
        let id = self.next_request_id();
        self.send(ControlRequest::pull_selection(id))
    }

    pub fn pull_table(&mut self) -> BridgeResult<Value> {
        let id = self.next_request_id();
        self.send(ControlRequest::pull_table(id))
    }

    pub fn pull_selection_structured(&mut self) -> BridgeResult<PulledSelection> {
        let resp = self.pull_selection()?;
        Ok(PulledSelection::from_response(resp))
    }

    pub fn pull_table_structured(&mut self) -> BridgeResult<PulledTable> {
        let resp = self.pull_table()?;
        Ok(PulledTable::from_response(resp))
    }

    pub fn poll_mutations(&mut self, since_epoch: u64) -> BridgeResult<Vec<PushEvent>> {
        let id = self.next_request_id();
        let resp = self.send(ControlRequest::poll_mutations(id, since_epoch))?;
        let events_val = resp
            .get("result")
            .and_then(|r| r.get("events").or_else(|| r.get("mutations")).or(Some(r)))
            .or_else(|| resp.get("events"));

        let Some(arr) = events_val.and_then(Value::as_array) else {
            return Ok(Vec::new());
        };

        Ok(arr
            .iter()
            .cloned()
            .map(|item| {
                serde_json::from_value::<PushEvent>(item.clone())
                    .unwrap_or(PushEvent::Unknown(item))
            })
            .collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;

    #[test]
    fn persistent_session_reuses_single_socket_with_control_key() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();

        let server = thread::spawn(move || {
            // Accept only ONE TCP connection and serve TWO sequential commands on it
            let (mut sock, _) = listener.accept().expect("accept");
            let mut reader = BufReader::new(sock.try_clone().expect("clone"));
            for expected_id in [1u64, 2u64] {
                let mut line = String::new();
                reader.read_line(&mut line).expect("read");
                let raw: Value = serde_json::from_str(line.trim()).expect("parse raw json");
                assert_eq!(raw["wordcraft-control-key"], "secret-token");
                assert_eq!(raw["control_key"], "secret-token");
                let req: ControlRequest = serde_json::from_value(raw).expect("parse request");
                assert_eq!(req.id, expected_id);
                assert_eq!(req.control_key.as_deref(), Some("secret-token"));
                assert_eq!(req.wordcraft_control_key.as_deref(), Some("secret-token"));
                let reply =
                    format!(r#"{{"id":{expected_id},"ok":true,"result":{{"seq":{expected_id}}}}}"#);
                writeln!(sock, "{reply}").expect("write");
            }
        });

        let mut session = WordCraftSession::localhost(port, Some("secret-token".to_string()));
        let r1 = session.pull_selection().expect("req 1");
        let r2 = session.pull_table().expect("req 2");
        assert_eq!(r1["result"]["seq"], 1);
        assert_eq!(r2["result"]["seq"], 2);
        server.join().expect("join");
    }

    #[test]
    fn reconnect_backoff_recovers_after_initial_drop() {
        let policy = ReconnectPolicy {
            max_attempts: 3,
            initial_backoff: Duration::from_millis(10),
            max_backoff: Duration::from_millis(30),
        };
        assert_eq!(policy.backoff_for_attempt(0), Duration::from_millis(10));
        assert_eq!(policy.backoff_for_attempt(1), Duration::from_millis(20));
        assert_eq!(policy.backoff_for_attempt(2), Duration::from_millis(30));
        assert_eq!(policy.backoff_for_attempt(5), Duration::from_millis(30));

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();

        let server = thread::spawn(move || {
            // Attempt 1: accept and immediately drop without replying
            let (sock1, _) = listener.accept().expect("accept 1");
            drop(sock1);

            // Attempt 2: accept, read heartbeat ping, and reply ok
            let (mut sock2, _) = listener.accept().expect("accept 2");
            let mut reader = BufReader::new(sock2.try_clone().expect("clone"));
            let mut line = String::new();
            reader.read_line(&mut line).expect("read");
            let req: ControlRequest = serde_json::from_str(line.trim()).expect("parse");
            assert_eq!(req.method, "ping");
            writeln!(sock2, r#"{{"id":{},"ok":true}}"#, req.id).expect("write");
        });

        let mut session = WordCraftSession::localhost(port, None).with_reconnect_policy(policy);
        assert!(
            session
                .heartbeat()
                .expect("heartbeat recovers on attempt 2")
        );
        server.join().expect("join");
    }

    #[test]
    fn atomic_send_batch_and_builder() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();

        let server = thread::spawn(move || {
            let (mut sock, _) = listener.accept().expect("accept");
            let mut reader = BufReader::new(sock.try_clone().expect("clone"));
            let mut line = String::new();
            reader.read_line(&mut line).expect("read");
            let req: ControlRequest = serde_json::from_str(line.trim()).expect("parse");
            assert_eq!(req.method, "batch");
            assert_eq!(req.params["atomic"], true);
            assert_eq!(req.params["commands"].as_array().map(Vec::len), Some(2));
            assert_eq!(req.params["commands"][0]["command"], "doc.insert_text");
            assert_eq!(req.params["commands"][1]["command"], "doc.apply_style");
            writeln!(
                sock,
                r#"{{"id":{},"ok":true,"result":{{"committed":2}}}}"#,
                req.id
            )
            .expect("write");
        });

        let mut builder = BatchBuilder::new();
        builder
            .push_execute("doc.insert_text", &serde_json::json!({ "text": "Hello" }))
            .push_raw(serde_json::json!({
                "command": "doc.apply_style",
                "args": { "style": "Heading1" }
            }));
        let commands = builder.into_commands();

        let mut session = WordCraftSession::localhost(port, None);
        let resp = session.send_batch(&commands).expect("atomic batch");
        assert_eq!(resp["result"]["committed"], 2);
        server.join().expect("join");
    }

    #[test]
    fn structured_selection_and_table_parsing() {
        let sel_from_obj = PulledSelection::from_response(serde_json::json!({
            "id": 1,
            "ok": true,
            "result": {
                "text": "Mean BMI = 24.3",
                "binding_id": "summary_bmi",
                "style_id": "Normal"
            }
        }));
        assert_eq!(sel_from_obj.text, "Mean BMI = 24.3");
        assert_eq!(sel_from_obj.binding_id.as_deref(), Some("summary_bmi"));
        assert_eq!(sel_from_obj.style_id.as_deref(), Some("Normal"));

        let sel_from_str = PulledSelection::from_response(serde_json::json!({
            "id": 2,
            "result": "Plain string selection"
        }));
        assert_eq!(sel_from_str.text, "Plain string selection");
        assert_eq!(sel_from_str.binding_id, None);

        let table_with_headers = PulledTable::from_response(serde_json::json!({
            "id": 3,
            "result": {
                "binding_id": "tbl_baseline",
                "headers": ["Group", "N", "Active"],
                "rows": [["Control", 42, false], ["Treated", 45, true]]
            }
        }));
        assert_eq!(table_with_headers.headers, vec!["Group", "N", "Active"]);
        assert_eq!(
            table_with_headers.rows,
            vec![
                vec!["Control", "42", "false"],
                vec!["Treated", "45", "true"]
            ]
        );
        assert_eq!(
            table_with_headers.binding_id.as_deref(),
            Some("tbl_baseline")
        );

        let table_matrix_nested = PulledTable::from_response(serde_json::json!({
            "id": 4,
            "result": {
                "table": {
                    "rows": [
                        ["Param", "Estimate", "P"],
                        ["Age", 0.42, 0.001],
                        ["Sex", null, true]
                    ]
                }
            }
        }));
        assert_eq!(table_matrix_nested.headers, vec!["Param", "Estimate", "P"]);
        assert_eq!(
            table_matrix_nested.rows,
            vec![vec!["Age", "0.42", "0.001"], vec!["Sex", "", "true"]]
        );
    }

    #[test]
    fn poll_mutations_parses_known_and_unknown_events() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();

        let server = thread::spawn(move || {
            let (mut sock, _) = listener.accept().expect("accept");
            let mut reader = BufReader::new(sock.try_clone().expect("clone"));
            let mut line = String::new();
            reader.read_line(&mut line).expect("read");
            let req: ControlRequest = serde_json::from_str(line.trim()).expect("parse");
            assert_eq!(req.method, "poll_mutations");
            assert_eq!(req.params["since_epoch"], 7);
            let reply = serde_json::json!({
                "id": req.id,
                "ok": true,
                "result": {
                    "events": [
                        { "event": "mutation", "payload": { "binding_id": "b1" } },
                        { "event": "document_saved", "path": "study.docx" },
                        { "event": "selection_changed", "binding_id": "b2" },
                        { "event": "heartbeat_ack" },
                        { "event": "future_custom_event", "extra": 99 }
                    ]
                }
            });
            writeln!(sock, "{reply}").expect("write");
        });

        let mut session = WordCraftSession::localhost(port, None);
        let events = session.poll_mutations(7).expect("poll_mutations");
        assert_eq!(events.len(), 5);
        assert!(matches!(events[0], PushEvent::Mutation { .. }));
        assert_eq!(
            events[1],
            PushEvent::DocumentSaved {
                path: Some("study.docx".to_string())
            }
        );
        assert_eq!(
            events[2],
            PushEvent::SelectionChanged {
                binding_id: Some("b2".to_string())
            }
        );
        assert_eq!(events[3], PushEvent::HeartbeatAck);
        assert!(matches!(events[4], PushEvent::Unknown(_)));
        server.join().expect("join");
    }
}
