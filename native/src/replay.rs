//! The core's networked engines (YouTube lessons, phone local sync) call their platform synchronously
//! (`Fetch`, `Host`). Over FFI the platform answers asynchronously, so each operation runs as a replay:
//! the operation is executed against the answers Flutter already has; every request it is missing is listed
//! (`need`) and nothing is committed. Flutter performs them (HTTP, or the pinned TLS exchange with the
//! desktop) and calls again with the answers, until the operation completes. Time and randomness are inputs,
//! so a replay sends byte-identical requests.
use mihrab_core::config::Platform;
use mihrab_core::sync_phone::{FollowUps, Host, PhoneSync, Tick};
use mihrab_core::youtube::{Fetch, Settings, YouTube, YtError};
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
// YouTube lessons

struct ReplayFetch<'a> {
    answers: &'a Value,
    need: Vec<Value>,
}

impl Fetch for ReplayFetch<'_> {
    fn get(&mut self, url: &str, accept: &str) -> Result<(u16, String), YtError> {
        match answer(&self.answers[url]) {
            Some(Ok(r)) => Ok(r),
            Some(Err(e)) => Err(YtError { message: e, status: None, code: None }),
            None => {
                if !self.need.iter().any(|n| n["url"] == url) {
                    self.need.push(json!({"url": url, "accept": accept}));
                }
                Err(YtError { message: NEED.into(), status: None, code: None })
            }
        }
    }
}

fn yt_error(e: YtError) -> Value {
    json!({"message": e.message, "status": e.status, "code": e.code})
}

/// `yt_run`: `op` (channels, add, remove, refresh, feed, lesson, another), `contexts`, `cache`, `saved`,
/// `now` (ISO), `nowMs`, `answers` ({url: {status, body} | {error}}) and the op's arguments.
/// Returns `{need}` or `{value | error, cacheWrite, configWrite}`.
pub fn youtube(v: &Value) -> Result<Value, String> {
    let platform = Platform::parse(v["platform"].as_str().unwrap_or("phone")).ok_or("Unknown platform")?;
    let saved_cache = v.get("cache").filter(|c| !c.is_null()).cloned();
    let mut yt = YouTube::new(platform, &v["contexts"], saved_cache, text(v, "now")?)?;
    let mut settings = Settings { platform, saved: v.get("saved").filter(|s| !s.is_null()).cloned(), now_ms: v["nowMs"].as_i64().unwrap_or(0) };
    let saved_before = settings.saved.clone();
    let empty = json!({});
    let mut fetch = ReplayFetch { answers: v.get("answers").unwrap_or(&empty), need: Vec::new() };
    let context = v["context"].as_str().unwrap_or("all").to_string();
    let result: Result<Value, YtError> = match text(v, "op")? {
        "channels" => Ok(Value::Array(yt.channels(&settings.config()))),
        "metadata" => Ok(yt.metadata().clone()),
        "add" => yt.add_channel(&mut fetch, &mut settings, &v["args"]),
        "remove" => yt.remove_channel(&mut settings, text(v, "key")?),
        "refresh" => yt.refresh(&mut fetch, &settings, &context),
        "feed" => yt.feed_state(&settings.config(), &context, Vec::new(), None),
        "lesson" => yt.lesson_by_id(&settings.config(), text(v, "id")?),
        "another" => yt.another_lesson(&settings.config(), &v["excluded"]),
        other => return Err(format!("Unsupported lessons operation {other}")),
    };
    if !fetch.need.is_empty() {
        return Ok(json!({"need": fetch.need}));
    }
    let config = settings.config();
    let cache_write = yt.cache_document(&config).map_err(|e| e.message)?;
    let config_write = if settings.saved != saved_before { settings.saved.clone() } else { None };
    let mut out = Map::new();
    match result {
        Ok(value) => out.insert("value".into(), value),
        Err(e) => out.insert("error".into(), yt_error(e)),
    };
    out.insert("cacheWrite".into(), cache_write.unwrap_or(Value::Null));
    out.insert("configWrite".into(), config_write.unwrap_or(Value::Null));
    Ok(Value::Object(out))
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
    fn lessons_list_the_feeds_they_need_then_complete() {
        let contexts: Value = serde_json::from_str(&std::fs::read_to_string("../assets/data/youtube-contexts.json").unwrap()).unwrap();
        let base = json!({"op": "refresh", "platform": "phone", "contexts": contexts, "now": "2026-12-01T10:00:00Z", "nowMs": 1_796_119_200_000i64});
        let first = youtube(&base).unwrap();
        let need = first["need"].as_array().cloned().unwrap_or_default();
        let mut answers = Map::new();
        for n in &need {
            answers.insert(n["url"].as_str().unwrap().into(), json!({"error": "offline"}));
        }
        let mut again = base.clone();
        again["answers"] = Value::Object(answers);
        let done = youtube(&again).unwrap();
        assert!(done.get("need").is_none(), "{done}");
        assert!(done.get("value").is_some() || done.get("error").is_some());
    }

    #[test]
    fn sync_loads_with_the_given_randomness_and_persists() {
        let r = sync(&json!({"op": "load", "random": "11".repeat(24), "nowMs": 1.0})).unwrap();
        let state: Value = serde_json::from_str(r["state"].as_str().unwrap()).unwrap();
        assert_eq!(state["phoneId"].as_str().unwrap().len(), 48);
        let s = sync(&json!({"op": "status"})).unwrap();
        assert!(s["value"].is_object());
    }
}
