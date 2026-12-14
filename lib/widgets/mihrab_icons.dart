// Exact SVG icons copied verbatim from Capacitor mihrab-phone (`src/ui/index.html`, `icons.js`, `settings-refresh.js`).
// Used across BottomNav, TopHeader, Prayer, Hadith, Wird, Lessons, Settings Hub, and Mushaf Reader
// so every icon matches Capacitor pixel-for-pixel (the sole intentional Material exception is the Hadith tab in BottomNav,
// which keeps Icons.history_edu_outlined per user preference).
library;

class MihrabIcons {
  const MihrabIcons._();

  // ---- Bottom Navigation (`index.html` line 912 `mobile-bottom-nav`) ----
  static const String navPrayers =
      '<path d="M4 22V11c0-5 5-6 8-10 3 4 8 5 8 10v11M2 22h20"/>'
      '<path d="M8 22V12c0-3 2-4 4-6 2 2 4 3 4 6v10M10 17h4"/>';

  static const String navQuran =
      '<path d="M12 5C9 2 5 2 2 3v11c4-1 7 0 10 3 3-3 6-4 10-3V3c-3-1-7-1-10 2Zm0 0v12"/>'
      '<path d="m6 18 12 5M18 18 6 23M5 6l4 1M5 9l4 1m6-3 4-1m-4 4 4-1"/>';

  static const String navAdhkar =
      '<circle cx="12" cy="4.2" r="2.05"/>'
      '<circle cx="6.6" cy="7.4" r="2.05"/><circle cx="17.4" cy="7.4" r="2.05"/>'
      '<circle cx="6.8" cy="13.2" r="2.05"/><circle cx="17.2" cy="13.2" r="2.05"/>'
      '<circle cx="12" cy="16.2" r="2.2"/>'
      '<path d="M12 18.5v3.3M10 21.6l2-1.8 2 1.8"/>';

  static const String navLessons =
      '<rect x="3" y="5" width="4.2" height="14.5" rx="1"/>'
      '<rect x="9.2" y="3.5" width="4.2" height="16" rx="1"/>'
      '<path d="m15.5 5.4 3.7-.9 2.2 14.2-3.7.9Z"/>'
      '<path d="M2.5 21.2h19"/>';

  static const String navSettings =
      '<circle cx="12" cy="12" r="3"/>'
      '<path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/>';

  // ---- Top Utility Bar (`index.html` lines 829-836) ----
  static const String info =
      '<circle cx="12" cy="12" r="9"/><path d="M12 11v6"/>'
      '<circle cx="12" cy="7" r=".8" fill="currentColor" stroke="none"/>';

  static const String globe =
      '<circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18"/>';

  static const String qibla =
      '<circle cx="12" cy="12" r="9"/><path d="m16 8-2 6-6 2 2-6z"/>';

  // ---- Prayer Screen (`index.html` lines 249-253, 395) ----
  static const String locPinOk =
      '<path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 1 1 13 0c0 5.4-6.5 11-6.5 11Z"/>'
      '<circle cx="12" cy="10" r="2.3"/>';

  static const String locPinOff =
      '<path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 11.4-4.2M18.2 12.1C17.2 16.5 12 21 12 21"/>'
      '<circle cx="12" cy="10" r="2.3"/><path d="M3 3l18 18"/>';

  static const String bell =
      '<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>';

  static const String bellOff =
      '<path d="M18 8a6 6 0 0 0-9.33-5M6.26 6.26A5.86 5.86 0 0 0 6 8c0 7-3 7-3 9h14M10 21h4M3 3l18 18"/>';

  // ---- Hadith Screen (`index.html` lines 287-327) ----
  static const String cubeBox =
      '<path d="M3 7l9-5 9 5v10l-9 5-9-5Zm0 0 9 5 9-5M12 12v10"/>';

  static const String eye =
      '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12Zm10-3a3 3 0 1 0 0 6 3 3 0 0 0 0-6"/>';

  static const String clock =
      '<path d="M12 8v5l3 2M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0"/>';

  static const String bookOpen =
      '<path d="M12 5C8 3 5 3 2 4v15c4-1 7-1 10 1 3-2 6-2 10-1V4c-4-1-7-1-10 1Zm0 0v15"/>';

  static const String bookmarkStar =
      '<path d="M6 3h12a1.5 1.5 0 0 1 1.5 1.5V21l-7.5-4.5L4.5 21V4.5A1.5 1.5 0 0 1 6 3Z"/>'
      '<path d="M12 7.5l.85 2 2.15.2-1.65 1.4.5 2.1L12 12.1l-1.85 1.1.5-2.1L9 9.7l2.15-.2Z"/>';

  static const String swapArrows =
      '<path d="M4 7h15m-4-4 4 4-4 4M20 17H5m4-4-4 4 4 4"/>';

  static const String copy =
      '<path d="M8 8h13v13H8ZM16 8V3H3v13h5"/>';

  static const String download =
      '<path d="M12 3v12m-4-4 4 4 4-4M3 16v5h18v-5"/>';

  static const String refreshSingle =
      '<path d="M20 12a8 8 0 1 1-2.34-5.66L20 8.5"/><path d="M20 3.5v5h-5"/>';

  static const String refreshDual =
      '<path d="M20 7V3m0 4h-4M4 17v4m0-4h4M5 8a8 8 0 0 1 13-3l2 2M4 17l2 2a8 8 0 0 0 13-3"/>';

  static const String externalLink =
      '<path d="M14 3h7v7m0-7L10 14M10 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-5"/>';

  static const String check =
      '<path d="m5 12 4 4 10-9"/>';

  static const String plus =
      '<path d="M12 5v14M5 12h14"/>';

  static const String shuffle =
      '<polyline points="16 3 21 3 21 8"/>'
      '<line x1="4" x2="21" y1="20" y2="3"/>'
      '<polyline points="21 16 21 21 16 21"/>'
      '<line x1="15" x2="21" y1="15" y2="21"/>'
      '<line x1="4" x2="9" y1="4" y2="9"/>';

  // ---- Settings Hub Rows (`settings-refresh.js` lines 100-109) ----
  static const String hubLanguage =
      '<path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c4 4 4 14 0 18-4-4-4-14 0-18z"/>';

  static const String hubAppearance =
      '<path d="M12 3v2m0 14v2M3 12h2m14 0h2M6 6l1 1m10 10 1 1M6 18l1-1M17 7l1-1M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z"/>';

  static const String hubNotifications =
      '<path d="M6 10a6 6 0 0 1 12 0v5l2 2H4l2-2zm4 10h4"/>';

  static const String hubResources =
      '<path d="M4 5h16v14H4zm0 8h16m-12 3h1"/>';

  static const String hubPerformance =
      '<path d="M4 19a9 9 0 1 1 16 0M12 14l4-5"/>';

  static const String hubSync =
      '<path d="M10 7l2-2a4 4 0 0 1 6 6l-2 2m-2 4-2 2a4 4 0 0 1-6-6l2-2m1 4 6-6"/>';

  static const String hubReport =
      '<path d="M5 4h14v12H11l-4 4v-4H5zm7 4v3m0 2h.01"/>';

  /// Layout switches of the wide view: back to the bottom dock, and open the side panel.
  static const String dockLayout =
      '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M8 16h8"/>';
  static const String sidebarLayout =
      '<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M15 4v16"/>';

  static const String moon =
      '<path d="M21 13A9 9 0 0 1 11 3a9 9 0 1 0 10 10Z"/>';

  static const String sun =
      '<circle cx="12" cy="12" r="4"/>'
      '<path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/>';

  static const String palette =
      '<path d="M12 3a9 9 0 1 0 0 18h1a2 2 0 0 0 0-4 2 2 0 0 1 0-4h5a3 3 0 0 0 3-3c0-4-4-7-9-7Z"/>'
      '<path d="M7 9h.01M10 6h.01M15 6h.01M6 13h.01"/>';

  static const String shieldCheck =
      '<path d="M12 3 4 6v6c0 5 8 9 8 9s8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>';

  static const String github =
      '<path fill="currentColor" stroke="none" d="M12 2a10 10 0 0 0-3.16 19.49c.5.09.68-.22.68-.48v-1.86c-2.78.6-3.37-1.18-3.37-1.18-.45-1.16-1.11-1.47-1.11-1.47-.91-.62.07-.61.07-.61 1 .07 1.53 1.03 1.53 1.03.89 1.53 2.34 1.09 2.91.83.09-.65.35-1.09.64-1.34-2.22-.25-4.56-1.11-4.56-4.94 0-1.09.39-1.99 1.03-2.69-.1-.25-.45-1.27.1-2.65 0 0 .84-.27 2.75 1.03a9.55 9.55 0 0 1 5 0c1.91-1.3 2.75-1.03 2.75-1.03.55 1.38.2 2.4.1 2.65.64.7 1.03 1.6 1.03 2.69 0 3.84-2.34 4.69-4.57 4.94.36.31.68.92.68 1.85v2.75c0 .27.18.58.69.48A10 10 0 0 0 12 2Z"/>';

  // ---- Adhkar Reader Navigation Arrow (`adhkar-ui.js` line 550) ----
  static const String arrowLeft =
      '<path d="M19 12H5m6-6-6 6 6 6"/>';

  static const String arrowRight =
      '<path d="M5 12h14m-6-6 6 6-6 6"/>';

  // ---- Mushaf Reader Bar Icons (`index.html` lines 1084-1160) ----
  static const String readerExit =
      '<path d="M9 4H4v16h5m2-8h9m-4-4 4 4-4 4"/>';

  static const String readerChevronDown =
      '<path d="m6 9 6 6 6-6"/>';

  static const String readerPages =
      '<path d="M12 5c-3-2-6-2-9-1v15c3-1 6-1 9 1 3-2 6-2 9-1V4c-3-1-6-1-9 1Zm0 0v15"/>';

  static const String readerVerticalCards =
      '<path d="M4 4h16M7 8h10M4 13h16M7 17h10M4 21h16"/>';

  static const String readerMoon =
      '<path d="M21 14.5A9 9 0 0 1 9.5 3 9 9 0 1 0 21 14.5Z"/>';

  static const String readerSliders =
      '<path d="M4 6h16M4 12h16M4 18h16"/><path d="M8 4v4m8 2v4m-6 2v4"/>';

  static const String readerSearch =
      '<path d="M15 15l5 5M17 11a6 6 0 1 1-12 0 6 6 0 0 1 12 0Z"/>';

  static const String readerBookmark =
      '<path d="M6 4h12v16l-6-4-6 4Z"/>';

  static const String readerPlay =
      '<path d="m8 5 12 7-12 7Z"/>';

  static const String readerPlayFilled =
      '<path fill="currentColor" stroke="none" d="M8 5.5v13l11-6.5-11-6.5Z"/>';

  static const String readerSaveDisk =
      '<path d="M5 3h12l3 3v15H4V3Z"/><path d="M8 3v6h8V3M8 21v-8h8v8"/>';

  static const String readerTranslate =
      '<path d="m5 8 6 6m-7 0 6-6 2-3M2 5h12M7 2h1m14 20-5-10-5 10m2-4h6"/>';

  static const String close =
      '<path d="m6 6 12 12M18 6 6 18"/>';
}
