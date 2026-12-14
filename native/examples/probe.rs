fn main() {
    let req = serde_json::json!({"action":"prayer_times","request":{"dateStr":"2026-11-29","lat":35.7595,"lng":-5.834,"timeZone":"Africa/Casablanca","countryCode":"MA","city":"طنجة","calculationMethodSelection":"auto","adjustments":{}}});
    let v = mihrab_core::api::dispatch(&req).unwrap();
    println!("{}", serde_json::to_string(&v).unwrap().chars().take(1500).collect::<String>());
    let t = mihrab_core::api::dispatch(&serde_json::json!({"action":"tajweed_at","edition":"hafs","surah":1,"ayah":2,"text":"ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ ۝٢"})).unwrap();
    println!("{}", serde_json::to_string(&t).unwrap().chars().take(600).collect::<String>());
}
