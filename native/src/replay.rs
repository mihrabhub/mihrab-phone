//! The core's networked engine (phone local sync) calls their platform synchronously
//! (`Fetch`, `Host`). Over FFI the platform answers asynchronously, so each operation runs as a replay:
//! the operation is executed against the answers Flutter already has; every request it is missing is listed
//! (`need`) and nothing is committed. Flutter performs them (HTTP, or the pinned TLS exchange with the
//! desktop) and calls again with the answers, until the operation completes. Time and randomness are inputs,
//! so a replay sends byte-identical requests.
use mihrab_core::sync_phone::{FollowUps, Host, PhoneSync, Tick};
use serde_json::{json, Map, Value};
use std::sync::Mutex;

const NEED: &str = "__mihrab_need__";

fn text<'a>(v: &'a Value, k: &str) -> Result<&'a str, String> {
    v[k].as_str().ok_or_else(|| format!("Missing {k}"))
}

fn answer(v: &Value) -> Option<Result<(u16, String), String>> {
    if v.is_null() {
        return None;
    }
    if let Some(e) = v.get("error").and_then(Value::as_str) {
        return Some(Err(e.to_string()));
    }
    Some(Ok((v["status"].as_u64().unwrap_or(0) as u16, v["body"].as_str().unwrap_or_default().to_string())))
}

// ------------------------------------------------------------------------------------------------------------
// Phone local sync

static SYNC: Mutex<Option<PhoneSync>> = Mutex::new(None);

struct ReplayHost<'a> {
    answers: &'a Value,
    need: Vec<Value>,
    state: Option<String>,
    config: Value,
    patches: Vec<Value>,
    events: Vec<Value>,
    device_name: Option<String>,
    permissions: (bool, bool),
    location: Value,
    now_ms: f64,
    random: Vec<u8>,
    drawn: usize,
}

impl ReplayHost<'_> {
    fn key(route: &str, body: &str) -> String {
        format!("{route}\n{body}")
    }
}

impl Host for ReplayHost<'_> {
    fn exchange(&mut self, host: &Value, pin: &Value, token: Option<&Value>, route: &str, body: &str) -> Result<(u16, String), String> {
        let key = Self::key(route, body);
        match answer(&self.answers[key.as_str()]) {
            Some(r) => r,
            None => {
                if !self.need.iter().any(|n| n["key"] == key.as_str()) {
                    self.need.push(json!({"key": key, "host": host, "pin": pin, "token": token, "route": route, "body": body}));
                }
                Err(NEED.into())
            }
        }
    }
    fn save_state(&mut self, state: &str) -> Result<(), String> {
        self.state = Some(state.to_string());
        Ok(())
    }
    fn device_name(&mut self) -> Option<String> {
        self.device_name.clone()
    }
    fn permission_states(&mut self) -> (bool, bool) {
        self.permissions
    }
    fn prayer_location(&mut self) -> Value {
        self.location.clone()
    }
    fn config_for_sync(&mut self) -> Value {
        self.config.clone()
    }
    fn save_settings(&mut self, patch: &Value) -> Result<(), String> {
        mihrab_core::sync_contract::merge_patch(&mut self.config, patch);
        self.patches.push(patch.clone());
        Ok(())
    }
    fn now_ms(&mut self) -> f64 {
        self.now_ms
    }
    fn random_bytes(&mut self) -> [u8; 24] {
        let mut out = [0u8; 24];
        for b in out.iter_mut() {
            *b = self.random.get(self.drawn).copied().unwrap_or(0);
            self.drawn += 1;
        }
        out
    }
    fn emit(&mut self, event: &str, payload: Value) {
        self.events.push(json!({"event": event, "payload": payload}));
    }
}

fn hex_bytes(s: &str) -> Vec<u8> {
    (0..s.len() / 2).filter_map(|i| u8::from_str_radix(&s[i * 2..i * 2 + 2], 16).ok()).collect()
}

fn ticks(f: FollowUps) -> Value {
    Value::Array(
        f.into_iter()
            .map(|t| json!({"automatic": t.automatic, "statusOnly": t.status_only, "desktopId": t.desktop_id, "resolution": t.resolution}))
            .collect(),
    )
}

/// `sync_run`: `op` (load, status, pair, finish, cancel, autoSync, configure, dropLocation, unlink, tick) with
/// `config` (settings as sync sees them), `deviceName`, `location`, `gps`, `precise`, `nowMs`, `random` (hex,
/// 24 bytes per draw), `answers` ({route\nbody: {status, body} | {error}}) and the op's arguments.
/// Returns `{need}` or `{value | error, state, patches, events, followUps}`.
pub fn sync(v: &Value) -> Result<Value, String> {
    let empty = json!({});
    let mut host = ReplayHost {
        answers: v.get("answers").unwrap_or(&empty),
        need: Vec::new(),
        state: None,
        config: v["config"].clone(),
        patches: Vec::new(),
        events: Vec::new(),
        device_name: v["deviceName"].as_str().map(String::from),
        permissions: (v["gps"].as_bool().unwrap_or(false), v["precise"].as_bool().unwrap_or(false)),
        location: v["location"].clone(),
        now_ms: v["nowMs"].as_f64().unwrap_or(0.0),
        random: hex_bytes(v["random"].as_str().unwrap_or_default()),
        drawn: 0,
    };
    let mut guard = SYNC.lock().map_err(|e| e.to_string())?;
    let op = text(v, "op")?;
    let mut follow = FollowUps::new();
    let (next, result) = if op == "load" {
        match PhoneSync::load(&mut host, v["stored"].as_str(), v["recovered"].as_bool().unwrap_or(false)) {
            Ok(s) => {
                let status = s.status();
                (Some(s), Ok(status))
            }
            Err(e) => (None, Err(e)),
        }
    } else {
        let mut s = guard.clone().ok_or("Local sync is not loaded")?;
        s.protocol_override = v.get("protocolVersion").and_then(Value::as_u64);
        let desktop = || text(v, "desktopId");
        let r = match op {
            "status" => Ok(s.status()),
            "pair" => s.pair(&mut host, text(v, "raw")?, &v["direction"], &v["groups"]),
            "finish" => s.finish(&mut host).map(|(value, f)| {
                follow = f;
                value
            }),
            "cancel" => Ok(s.cancel()),
            "autoSync" => s.set_auto_sync(&mut host, &v["enabled"]).map(|(value, f)| {
                follow = f;
                value
            }),
            "configure" => s.configure(&mut host, desktop()?, &v["direction"], &v["groups"]),
            "dropLocation" => s.drop_location(&mut host, desktop()?),
            "unlink" => s.unlink(&mut host, desktop()?),
            "tick" => s.tick(
                &mut host,
                Tick {
                    automatic: v["automatic"].as_bool().unwrap_or(false),
                    status_only: v["statusOnly"].as_bool().unwrap_or(false),
                    desktop_id: v["desktopId"].as_str().map(String::from),
                    resolution: v.get("resolution").filter(|r| !r.is_null()).cloned(),
                },
            ),
            other => return Err(format!("Unsupported sync operation {other}")),
        };
        (Some(s), r)
    };
    if !host.need.is_empty() {
        return Ok(json!({"need": host.need}));
    }
    if let Some(s) = next {
        *guard = Some(s);
    }
    let mut out = Map::new();
    match result {
        Ok(value) => out.insert("value".into(), value),
        Err(e) => out.insert("error".into(), e.to_json()),
    };
    out.insert("state".into(), host.state.map(Value::String).unwrap_or(Value::Null));
    out.insert("patches".into(), Value::Array(host.patches));
    out.insert("events".into(), Value::Array(host.events));
    out.insert("followUps".into(), ticks(follow));
    Ok(Value::Object(out))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sync_loads_with_the_given_randomness_and_persists() {
        let r = sync(&json!({"op": "load", "random": "11".repeat(24), "nowMs": 1.0})).unwrap();
        let state: Value = serde_json::from_str(r["state"].as_str().unwrap()).unwrap();
        assert_eq!(state["phoneId"].as_str().unwrap().len(), 48);
        let s = sync(&json!({"op": "status"})).unwrap();
        assert!(s["value"].is_object());
    }
}
