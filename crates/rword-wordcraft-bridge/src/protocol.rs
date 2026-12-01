use serde::{Deserialize, Deserializer, Serialize, Serializer};
use serde_json::Value;

/// NDJSON request targeting `WordCraft`'s loopback control channel (`wordcraft --control <PORT>`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ControlRequest {
    pub id: u64,
    pub method: String,
    #[serde(default)]
    pub params: Value,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub control_key: Option<String>,
    #[serde(
        rename = "wordcraft-control-key",
        skip_serializing_if = "Option::is_none"
    )]
    pub wordcraft_control_key: Option<String>,
}

impl ControlRequest {
    #[must_use]
    pub fn new(id: u64, method: impl Into<String>, params: Value) -> Self {
        Self {
            id,
            method: method.into(),
            params,
            control_key: None,
            wordcraft_control_key: None,
        }
    }

    #[must_use]
    pub fn with_control_key(mut self, key: Option<String>) -> Self {
        self.control_key.clone_from(&key);
        self.wordcraft_control_key = key;
        self
    }

    #[must_use]
    pub fn list_commands(id: u64) -> Self {
        Self::new(id, "list_commands", Value::Object(serde_json::Map::new()))
    }

    #[must_use]
    pub fn execute(id: u64, command_id: impl Into<String>, args: &Value) -> Self {
        Self::new(
            id,
            "execute",
            serde_json::json!({ "command": command_id.into(), "args": args }),
        )
    }

    #[must_use]
    pub fn batch(id: u64, commands: &[Value]) -> Self {
        Self::new(id, "batch", serde_json::json!({ "commands": commands }))
    }

    #[must_use]
    pub fn atomic_batch(id: u64, commands: &[Value]) -> Self {
        Self::new(
            id,
            "batch",
            serde_json::json!({ "commands": commands, "atomic": true }),
        )
    }

    #[must_use]
    pub fn heartbeat(id: u64) -> Self {
        Self::new(id, "ping", Value::Object(serde_json::Map::new()))
    }

    #[must_use]
    pub fn inspect_document(id: u64) -> Self {
        Self::new(
            id,
            "inspect_document",
            Value::Object(serde_json::Map::new()),
        )
    }

    #[must_use]
    pub fn pull_selection(id: u64) -> Self {
        Self::new(
            id,
            "inspect_document",
            serde_json::json!({ "scope": "selection" }),
        )
    }

    #[must_use]
    pub fn pull_table(id: u64) -> Self {
        Self::new(
            id,
            "inspect_document",
            serde_json::json!({ "scope": "selected_table" }),
        )
    }

    /// Poll structured document mutations emitted by the native `WordCraft` viewer since `since_epoch`.
    #[must_use]
    pub fn poll_mutations(id: u64, since_epoch: u64) -> Self {
        Self::new(
            id,
            "poll_mutations",
            serde_json::json!({ "since_epoch": since_epoch }),
        )
    }

    /// Push a forward surgical binding update (plot, table, or prose) to a live `<w:sdt>` in `WordCraft`.
    #[must_use]
    pub fn push_binding_patch(
        id: u64,
        binding_id: impl Into<String>,
        payload: &Value,
        sync_epoch: u64,
    ) -> Self {
        Self::new(
            id,
            "execute",
            serde_json::json!({
                "command": "sdt.update_binding",
                "args": {
                    "binding_id": binding_id.into(),
                    "payload": payload,
                    "sync_epoch": sync_epoch,
                }
            }),
        )
    }
}

/// Fluent builder for constructing atomic `WordCraft` batch command requests.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct BatchBuilder {
    commands: Vec<Value>,
}

impl BatchBuilder {
    #[must_use]
    pub const fn new() -> Self {
        Self {
            commands: Vec::new(),
        }
    }

    pub fn push_execute(&mut self, command_id: impl Into<String>, args: &Value) -> &mut Self {
        self.commands.push(serde_json::json!({
            "command": command_id.into(),
            "args": args,
        }));
        self
    }

    pub fn push_raw(&mut self, command: Value) -> &mut Self {
        self.commands.push(command);
        self
    }

    #[must_use]
    pub fn build(&self, id: u64) -> ControlRequest {
        ControlRequest::atomic_batch(id, &self.commands)
    }

    #[must_use]
    pub fn into_commands(self) -> Vec<Value> {
        self.commands
    }
}

/// Structured representation of a selection pulled from `WordCraft`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PulledSelection {
    pub text: String,
    pub binding_id: Option<String>,
    pub style_id: Option<String>,
    pub raw: Value,
}

impl PulledSelection {
    #[must_use]
    pub fn from_response(val: Value) -> Self {
        let payload = val.get("result").unwrap_or(&val);
        let selection_obj = payload.get("selection");

        let text = match payload {
            Value::String(s) => s.clone(),
            _ => payload
                .get("text")
                .and_then(Value::as_str)
                .or_else(|| selection_obj.and_then(Value::as_str))
                .or_else(|| {
                    selection_obj
                        .and_then(|sel| sel.get("text"))
                        .and_then(Value::as_str)
                })
                .unwrap_or_default()
                .to_owned(),
        };

        let binding_id = payload
            .get("binding_id")
            .and_then(Value::as_str)
            .or_else(|| {
                selection_obj
                    .and_then(|sel| sel.get("binding_id"))
                    .and_then(Value::as_str)
            })
            .map(str::to_owned);

        let style_id = payload
            .get("style_id")
            .and_then(Value::as_str)
            .or_else(|| {
                selection_obj
                    .and_then(|sel| sel.get("style_id"))
                    .and_then(Value::as_str)
            })
            .map(str::to_owned);

        Self {
            text,
            binding_id,
            style_id,
            raw: val,
        }
    }
}

/// Structured representation of a table pulled from `WordCraft`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PulledTable {
    pub headers: Vec<String>,
    pub rows: Vec<Vec<String>>,
    pub binding_id: Option<String>,
    pub raw: Value,
}

fn value_to_cell_string(val: &Value) -> String {
    match val {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        other => other.to_string(),
    }
}

impl PulledTable {
    #[must_use]
    pub fn from_response(val: Value) -> Self {
        let root = val.get("result").unwrap_or(&val);
        let table_obj = root.get("table").unwrap_or(root);

        let binding_id = table_obj
            .get("binding_id")
            .or_else(|| root.get("binding_id"))
            .and_then(Value::as_str)
            .map(str::to_owned);

        let explicit_headers = table_obj
            .get("headers")
            .or_else(|| root.get("headers"))
            .and_then(Value::as_array)
            .map(|arr| arr.iter().map(value_to_cell_string).collect::<Vec<_>>());

        let mut parsed_rows = table_obj
            .get("rows")
            .or_else(|| root.get("rows"))
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(|row| {
                        row.as_array()
                            .map(|cells| cells.iter().map(value_to_cell_string).collect::<Vec<_>>())
                    })
                    .collect::<Vec<_>>()
            })
            .unwrap_or_default();

        let (headers, rows) = match explicit_headers {
            Some(hdrs) => (hdrs, parsed_rows),
            None if !parsed_rows.is_empty() => {
                let hdrs = parsed_rows.remove(0);
                (hdrs, parsed_rows)
            }
            None => (Vec::new(), Vec::new()),
        };

        Self {
            headers,
            rows,
            binding_id,
            raw: val,
        }
    }
}

/// Asynchronous or polled events emitted by a live `WordCraft` session.
#[derive(Debug, Clone, PartialEq)]
pub enum PushEvent {
    Mutation { payload: Value },
    DocumentSaved { path: Option<String> },
    SelectionChanged { binding_id: Option<String> },
    HeartbeatAck,
    Unknown(Value),
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "event", rename_all = "snake_case")]
enum KnownPushEvent {
    Mutation {
        #[serde(default)]
        payload: Value,
    },
    DocumentSaved {
        #[serde(default)]
        path: Option<String>,
    },
    SelectionChanged {
        #[serde(default)]
        binding_id: Option<String>,
    },
    HeartbeatAck,
}

impl Serialize for PushEvent {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        match self {
            Self::Mutation { payload } => KnownPushEvent::Mutation {
                payload: payload.clone(),
            }
            .serialize(serializer),
            Self::DocumentSaved { path } => {
                KnownPushEvent::DocumentSaved { path: path.clone() }.serialize(serializer)
            }
            Self::SelectionChanged { binding_id } => KnownPushEvent::SelectionChanged {
                binding_id: binding_id.clone(),
            }
            .serialize(serializer),
            Self::HeartbeatAck => KnownPushEvent::HeartbeatAck.serialize(serializer),
            Self::Unknown(raw) => raw.serialize(serializer),
        }
    }
}

impl<'de> Deserialize<'de> for PushEvent {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let raw = Value::deserialize(deserializer)?;
        match serde_json::from_value::<KnownPushEvent>(raw.clone()) {
            Ok(KnownPushEvent::Mutation { payload }) => Ok(Self::Mutation { payload }),
            Ok(KnownPushEvent::DocumentSaved { path }) => Ok(Self::DocumentSaved { path }),
            Ok(KnownPushEvent::SelectionChanged { binding_id }) => {
                Ok(Self::SelectionChanged { binding_id })
            }
            Ok(KnownPushEvent::HeartbeatAck) => Ok(Self::HeartbeatAck),
            Err(_) => Ok(Self::Unknown(raw)),
        }
    }
}
