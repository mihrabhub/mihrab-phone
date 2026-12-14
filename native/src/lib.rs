//! C ABI for Dart FFI. One entry point keeps the contract identical on every platform:
//! request JSON in -> {"ok":true,"data":...} or {"ok":false,"error":"..."} out (UTF-8, NUL-terminated).
//! The caller must release every returned pointer with `mihrab_free`.
use std::ffi::{c_char, CStr, CString};

mod qr;
mod replay;

fn respond(value: serde_json::Value) -> *mut c_char {
    CString::new(value.to_string()).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// `request` must be a valid NUL-terminated UTF-8 string or null.
#[no_mangle]
pub unsafe extern "C" fn mihrab_execute(request: *const c_char) -> *mut c_char {
    if request.is_null() {
        return respond(serde_json::json!({"ok": false, "error": "null request"}));
    }
    let text = match CStr::from_ptr(request).to_str() {
        Ok(t) => t,
        Err(_) => return respond(serde_json::json!({"ok": false, "error": "request is not UTF-8"})),
    };
    let parsed: serde_json::Value = match serde_json::from_str(text) {
        Ok(v) => v,
        Err(e) => return respond(serde_json::json!({"ok": false, "error": format!("invalid JSON: {e}")})),
    };
    let result = match parsed["action"].as_str() {
        Some("yt_run") => replay::youtube(&parsed),
        Some("sync_run") => replay::sync(&parsed),
        _ => mihrab_core::api::dispatch(&parsed),
    };
    match result {
        Ok(data) => respond(serde_json::json!({"ok": true, "data": data})),
        Err(error) => respond(serde_json::json!({"ok": false, "error": error})),
    }
}

/// # Safety
/// `ptr` must come from `mihrab_execute` and be freed once.
#[no_mangle]
pub unsafe extern "C" fn mihrab_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

/// Reads a QR code from greyscale pixels (one byte per pixel). Returns the text (free with `mihrab_free`) or
/// null when no code is readable. Kept apart from the JSON contract so camera frames need no encoding.
/// # Safety
/// `pixels` must point to `width * height` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn mihrab_qr_decode(pixels: *const u8, width: usize, height: usize) -> *mut c_char {
    if pixels.is_null() || width == 0 || height == 0 {
        return std::ptr::null_mut();
    }
    let data = std::slice::from_raw_parts(pixels, width * height);
    match qr::decode_grey(width, height, data) {
        Some(text) => CString::new(text).map(CString::into_raw).unwrap_or(std::ptr::null_mut()),
        None => std::ptr::null_mut(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn call(req: &str) -> serde_json::Value {
        let c = CString::new(req).unwrap();
        let out = unsafe { mihrab_execute(c.as_ptr()) };
        let v = serde_json::from_str(unsafe { CStr::from_ptr(out) }.to_str().unwrap()).unwrap();
        unsafe { mihrab_free(out) };
        v
    }
    #[test]
    fn round_trips_the_shared_contract() {
        assert_eq!(call(r#"{"action":"core_info"}"#)["ok"], true);
        assert_eq!(call(r#"{"action":"normalize","text":"تَبَٰرَكَ"}"#)["data"]["text"], "تبارك");
        let b = call(r#"{"action":"quran_bounds","edition":"hafs","unit":"juz","start":29,"end":29}"#);
        assert_eq!(b["ok"], true, "{b}");
        assert_eq!(call("not json")["ok"], false);
    }

    #[test]
    fn geography_and_prayer_day_through_the_contract() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../mihrab-desktop/data/geography");
        let read = |f: &str| std::fs::read_to_string(dir.join(f)).unwrap();
        let init = call(&format!(r#"{{"action":"geo_init","countries":{}}}"#, read("countries.json")));
        assert_eq!(init["ok"], true, "{init}");
        let added = call(&format!(r#"{{"action":"geo_add_cities","code":"MA","cities":{}}}"#, read("MA.json")));
        assert_eq!(added["data"], true, "{added}");
        let cities = call(r#"{"action":"geo_cities","code":"MA"}"#);
        let rabat = cities["data"].as_array().unwrap().iter().find(|c| c["id"] == "rabat").unwrap().clone();
        let config = serde_json::json!({"location": {"city": rabat["city"], "country": rabat["country"], "countryCode": "MA",
            "lat": rabat["lat"], "lng": rabat["lng"], "timeZone": rabat["timeZone"], "calculationMethod": "Habous", "calculationMethodSelection": "auto"}});
        let day = call(&serde_json::json!({"action":"prayer_day","config":config,"nowMs":1796000000000.0,"deviceZone":"Africa/Casablanca"}).to_string());
        assert_eq!(day["ok"], true, "{day}");
        assert_eq!(day["data"]["prayers"].as_array().unwrap().len(), 6, "{day}");
    }
}
