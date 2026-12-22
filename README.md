<p align="center"><strong>English</strong> · <a href="README_AR.md">العربية</a></p>

# Mihrab for Phone

Mihrab is a calm, offline-first Android companion for **prayer times, Qibla compass, Quran reading & memorization (Hafs and Warsh), Adhkar, authentic Hadiths, audio lessons & Islamic books, and Zakat calculation**, featuring native Flutter performance, a Rust calculation core, a home-screen widget, rich themes, and 7 interface languages.

This project is dedicated as a **Waqf (ongoing charity) for the sake of Allah Almighty for Muslims worldwide** — free, ad-free, subscription-free, and requiring no account.

- **Website:** [mihrabhub.com](https://mihrabhub.com)
- **Privacy Policy:** [mihrabhub.com/privacy](https://mihrabhub.com/privacy/)

## Download

- [Latest Release (`v1.0.5`)](https://github.com/mihrabhub/mihrab-phone/releases/tag/v1.0.5)
- [All Releases](https://github.com/mihrabhub/mihrab-phone/releases)

## What's New in [1.0.5](https://github.com/mihrabhub/mihrab-phone/releases/tag/v1.0.5)

### Native Flutter + Rust Rebuild
- **Rebuilt from the ground up in Flutter with a shared Rust core (`mihrab-core`)**: Faster startup, smoother scrolling, lower memory usage, and native Android integration while keeping the same package ID (`com.mihrab.mobile`) for seamless updates.

### Zakat Calculator & Local Asset Log
- **Madhhab & Country-Aware Zakat Calculator**: Computes Zakat across the four schools of jurisprudence and documented national rules using live or manual metal/currency prices.
- **Protected Local Asset & Hawl Log**: Track balances, income, and major expenses privately on your device (protected by your device lock) so Mihrab follows your Hawl and Zakat date automatically.

### Audio Lessons & Books Library
- **Curated Scholar Audio & Islamic Books**: Browse and listen to structured audio lectures and classical texts with offline downloads, bookmarks, notes, playlists, and duration-based picks («How much time do you have?»).

### Prayer Engine, Quran, Adhkar, Hadith & 7-Language Polish
- **Calibrated Offline Prayer Engine**: Calibrated against official calendars in 23 countries, with Hijri calendar settings, Qibla compass, customizable Adhan alerts, and home-screen widget.
- **Quran & Daily Wird**: Hafs and Warsh narrations, Tajweed color coding, downloadable recitations, translations, and daily Khatma / memorization tracking.
- **Adhkar, Tasbih & Hadiths**: Full-screen Adhkar reader with bead progress rail, Tasbih counter, and explained Hadiths with offline search and shareable cards.
- **Complete 7-Language Support (`ar`, `en`, `fr`, `tr`, `id`, `ur`, `bn`)**: Phonetic transliteration for all 114 surahs, Hijri months, scholars, and narrators, plus CLDR country names and proper script fallbacks.

## Project Structure

```text
mihrab-phone/
├── pubspec.yaml                     # Flutter app manifest & dependencies
├── lib/
│   ├── core/                        # App state, Rust FFI bridge, Hijri calendar, NetGuard
│   ├── screens/                     # Prayer, Hadith, Mushaf, Wird, Adhkar, Lessons, Settings
│   ├── zakat/                       # Zakat calculator, fiqh rules, and local asset log
│   ├── lessons/                     # Audio player, offline cache, books & playlists
│   ├── nabra/                       # Local assistant & memorization repeat scripting
│   ├── widgets/                     # Shared UI chrome, icons, and vector canvas
│   ├── i18n.dart                    # 7-language localization & phonetic name tables
│   └── theme.dart                   # Themes, palettes, and font fallback stack
├── native/                          # Rust native library (FFI core)
├── assets/
│   ├── locales/                     # 7-language catalogs, surah-names.json, islamic-names.json
│   ├── geography/                   # Offline city database & CLDR country-names.json
│   ├── quran/                       # Hafs & Warsh layouts, verses, and translations
│   └── data/                        # Adhkar, Hadiths, and recitation catalog
├── android/                         # Android Gradle project (com.mihrab.mobile)
└── test/                            # Unit, widget, and store-capture tests
```

## Build from Source

Requires Flutter SDK, Rust toolchain (`cargo`), Android SDK, and JDK 17:

```sh
flutter pub get
flutter build apk --release
```

## Credits

Much of the Islamic content in Mihrab comes from these three free services. May Allah reward everyone who works on them:

- **[IslamHouse.com](https://islamhouse.com)**: the scholars' audio lessons and most of the Arabic books in the library.
- **[HadeethEnc.com](https://hadeethenc.com)**: the hadiths and their explanations, both those built into the app and those fetched on request.
- **[QuranEnc.com](https://quranenc.com)**: the translations of the meanings of the Quran in English, French, Turkish, Indonesian, Urdu, and Bengali. The app names each translation's author and version.

Other data, fonts, and libraries are listed in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

## License & Rights

This project is released under the **[Mihrab Waqf Source-Available License v2.0](LICENSE)** ([النسخة العربية](LICENSE_AR.md)):

- **Permitted (Strictly Non-Commercial)**: You may use, study, modify, and redistribute this project **only** for non-commercial purposes that comply with the license conditions, including preserving `LICENSE`, `NOTICE`, and clear attribution.
- **Strictly Prohibited**: Any commercial use, ads, tracking, or user data monetization is strictly forbidden.
- Third-party libraries, fonts, and external content remain subject to their own respective licenses (see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)).
