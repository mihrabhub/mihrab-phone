// Readable Books & Mutun service ("الكتب والمتون") — 1:1 Print-Matched Architecture:
// - Pages match original printed/PDF edition 1:1 (immutable page count & coordinates for future audio-text sync)
// - Real structured Table of Contents (toc -> pageIndex)
// - Custom Reading Lists ("القوائم"), Book Notes / Fawaid ("الفوائد"), Offline Downloads ("التنزيلات"), Favorites
// - Orthogonal Reading Format (Formatted Text | Original PDF) & Display Mode (Vertical Scroll | Horizontal Pages)
// - Font family preference (Amiri, IBMPlexSansArabic, Hafs)
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../lessons/library_service.dart';
import 'extra_sources.dart';
import 'islamhouse_catalog.dart';
import '../core/net_guard.dart';

enum BookPaperTheme { mihrab, ivory, dark }

enum BookSourceFormat { text, pdf }

enum BookLayoutMode { scroll, paged }

enum BookFontFamily { amiri, ibmPlex, system }

class BookCategory {
  const BookCategory({required this.id, required this.ar, required this.en});
  final String id;
  final String ar;
  final String en;
}

const List<BookCategory> kBookCategories = [
  BookCategory(id: 'aqeedah', ar: 'العقيدة', en: 'Aqeedah'),
  BookCategory(id: 'hadith', ar: 'الحديث', en: 'Hadith'),
  BookCategory(id: 'quran', ar: 'القرآن', en: 'Quran'),
  BookCategory(id: 'fiqh', ar: 'الفقه', en: 'Fiqh'),
  BookCategory(id: 'arabic', ar: 'العربية', en: 'Arabic'),
  BookCategory(id: 'seerah', ar: 'السيرة', en: 'Seerah'),
  BookCategory(id: 'general', ar: 'الكتب الشرعية العامة', en: 'General Islamic'),
];

/// Inline marks written by `tools/book_pages.py` inside paragraph strings (private-use code points):
/// U+E000/U+E001 bold on/off, U+E002/U+E003 accent colour on/off.
final RegExp bookInlineMarks = RegExp('[-]');

/// A paragraph without its inline formatting marks (for search, word counts, snippets).
String plainBookText(String s) => s.replaceAll(bookInlineMarks, '');

class BookPage {
  const BookPage({
    required this.number,
    required this.paragraphs,
    this.headings = const {},
    this.footnotes = const [],
    this.centered = const {},
    this.lists = const {},
    this.footnoteStart = 1,
  });

  /// The printed page number in the official PDF.
  final int number;
  final List<String> paragraphs;
  final Set<int> headings;
  final List<String> footnotes;
  final Set<int> centered;
  final Set<int> lists;

  /// Number of this page's first footnote (books that number footnotes continuously).
  final int footnoteStart;

  int get wordCount => paragraphs.fold<int>(
      0, (s, p) => s + plainBookText(p).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length);

  Map<String, Object?> toJson() => {
        'number': number,
        'paragraphs': paragraphs,
        if (headings.isNotEmpty) 'headings': headings.toList(),
        if (footnotes.isNotEmpty) 'footnotes': footnotes,
        if (centered.isNotEmpty) 'centered': centered.toList(),
        if (lists.isNotEmpty) 'lists': lists.toList(),
        if (footnoteStart != 1) 'footnoteStart': footnoteStart,
      };
}

class BookTocEntry {
  const BookTocEntry({required this.title, required this.pageIndex});
  final String title;
  final int pageIndex;

  Map<String, Object?> toJson() => {'title': title, 'pageIndex': pageIndex};
}

class ReadableBook {
  const ReadableBook({
    required this.id,
    required this.section,
    required this.lang,
    required this.title,
    required this.author,
    required this.authorShort,
    required this.field,
    required this.fieldLabelAr,
    required this.fieldLabelEn,
    required this.hasAudio,
    required this.audioKeywords,
    required this.descriptionAr,
    required this.descriptionEn,
    required this.pages,
    required this.toc,
    this.editor = '',
    this.edition = '',
    this.publisher = '',
    this.pdfUrl = '',
    this.authorId = 0,
    this.hidden = false,
    this.sizeLabel = '',
  });

  final String id;
  final String section;
  final String lang;
  final String title;
  final String author;
  final String authorShort;
  final String field;
  final String fieldLabelAr;
  final String fieldLabelEn;
  final bool hasAudio;
  final List<String> audioKeywords;
  final String descriptionAr;
  final String descriptionEn;
  final List<BookPage> pages;
  final List<BookTocEntry> toc;
  final String editor;
  final String edition;
  final String publisher;
  final String pdfUrl;

  /// IslamHouse author id (0 = unknown).
  final int authorId;

  /// Not shown to regular users yet (only developer mode sees it, with an eye-slash badge).
  final bool hidden;

  /// PDF size as IslamHouse reports it, e.g. "2.46 MB".
  final String sizeLabel;

  /// Same book with generated text pages (OpenITI / Quranpedia) for the formatted reader.
  ReadableBook withPages(List<BookPage> newPages, List<BookTocEntry> newToc) => ReadableBook(
        id: id, section: section, lang: lang, title: title, author: author, authorShort: authorShort,
        field: field, fieldLabelAr: fieldLabelAr, fieldLabelEn: fieldLabelEn, hasAudio: hasAudio,
        audioKeywords: audioKeywords, descriptionAr: descriptionAr, descriptionEn: descriptionEn,
        pages: newPages, toc: newToc.isEmpty ? toc : newToc, editor: editor, edition: edition,
        publisher: publisher, pdfUrl: pdfUrl, authorId: authorId, hidden: hidden, sizeLabel: sizeLabel,
      );

  int get totalWords => pages.fold<int>(0, (s, p) => s + p.wordCount);
  int get estimatedMinutes => (totalWords / 140).ceil().clamp(1, 999);

  /// Returns the closest TOC heading title at or before [pageIndex].
  String headingForPage(int pageIndex) {
    var best = title;
    for (final entry in toc) {
      if (entry.pageIndex <= pageIndex) {
        best = entry.title;
      } else {
        break;
      }
    }
    return best;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'section': section,
        'lang': lang,
        'title': title,
        'author': author,
        'authorShort': authorShort,
        'field': field,
        'fieldLabelAr': fieldLabelAr,
        'fieldLabelEn': fieldLabelEn,
        'hasAudio': hasAudio,
        'audioKeywords': audioKeywords,
        'descriptionAr': descriptionAr,
        'descriptionEn': descriptionEn,
        if (editor.isNotEmpty) 'editor': editor,
        if (edition.isNotEmpty) 'edition': edition,
        if (publisher.isNotEmpty) 'publisher': publisher,
        if (pdfUrl.isNotEmpty) 'pdfUrl': pdfUrl,
        'pages': [for (final p in pages) p.toJson()],
        'toc': [for (final t in toc) t.toJson()],
      };
}

class BookProgress {
  const BookProgress({
    this.pageIndex = 0,
    this.scrollFraction = 0.0,
    this.lastOpenedMs = 0,
    this.favorite = false,
    this.pageCount = 0,
  });

  final int pageIndex;
  /// Page count of the book's PDF, learned when it was opened (0 = never opened).
  final int pageCount;
  final double scrollFraction;
  final int lastOpenedMs;
  final bool favorite;

  BookProgress copyWith({
    int? pageIndex,
    double? scrollFraction,
    int? lastOpenedMs,
    bool? favorite,
    int? pageCount,
  }) =>
      BookProgress(
        pageCount: pageCount ?? this.pageCount,
        pageIndex: pageIndex ?? this.pageIndex,
        scrollFraction: scrollFraction ?? this.scrollFraction,
        lastOpenedMs: lastOpenedMs ?? this.lastOpenedMs,
        favorite: favorite ?? this.favorite,
      );

  Map<String, Object?> toJson() => {
        'pageIndex': pageIndex,
        'scrollFraction': scrollFraction,
        'lastOpenedMs': lastOpenedMs,
        'favorite': favorite,
        if (pageCount > 0) 'pageCount': pageCount,
      };

  factory BookProgress.fromJson(Map m) => BookProgress(
        pageIndex: ((m['pageIndex'] ?? m['chapterIndex']) as num?)?.toInt() ?? 0,
        scrollFraction: ((m['scrollFraction'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
        lastOpenedMs: (m['lastOpenedMs'] as num?)?.toInt() ?? 0,
        favorite: m['favorite'] == true,
        pageCount: (m['pageCount'] as num?)?.toInt() ?? 0,
      );
}

class BookList {
  const BookList({
    required this.id,
    required this.name,
    required this.bookIds,
    required this.createdMs,
  });

  final String id;
  final String name;
  final List<String> bookIds;
  final int createdMs;

  BookList copyWith({String? name, List<String>? bookIds}) => BookList(
        id: id,
        name: name ?? this.name,
        bookIds: bookIds ?? this.bookIds,
        createdMs: createdMs,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'bookIds': bookIds,
        'createdMs': createdMs,
      };

  factory BookList.fromJson(Map m) => BookList(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        bookIds: [for (final id in (m['bookIds'] as List?) ?? const []) '$id'],
        createdMs: (m['createdMs'] as num?)?.toInt() ?? 0,
      );
}

class BookNote {
  const BookNote({
    required this.id,
    required this.bookId,
    required this.bookTitle,
    required this.pageIndex,
    required this.pageLabel,
    required this.text,
    required this.createdMs,
  });

  final String id;
  final String bookId;
  final String bookTitle;
  final int pageIndex;
  final String pageLabel;
  final String text;
  final int createdMs;

  Map<String, Object?> toJson() => {
        'id': id,
        'bookId': bookId,
        'bookTitle': bookTitle,
        'pageIndex': pageIndex,
        'pageLabel': pageLabel,
        'text': text,
        'createdMs': createdMs,
      };

  factory BookNote.fromJson(Map m) => BookNote(
        id: '${m['id'] ?? ''}',
        bookId: '${m['bookId'] ?? ''}',
        bookTitle: '${m['bookTitle'] ?? ''}',
        pageIndex: ((m['pageIndex'] ?? m['chapterIndex']) as num?)?.toInt() ?? 0,
        pageLabel: '${m['pageLabel'] ?? m['chapterTitle'] ?? ''}',
        text: '${m['text'] ?? ''}',
        createdMs: (m['createdMs'] as num?)?.toInt() ?? 0,
      );
}

class BookDownload {
  const BookDownload({
    required this.bookId,
    required this.bytes,
    required this.savedMs,
    this.localPdfPath = '',
  });

  final String bookId;
  final int bytes;
  final int savedMs;
  final String localPdfPath;

  Map<String, Object?> toJson() => {
        'bookId': bookId,
        'bytes': bytes,
        'savedMs': savedMs,
        if (localPdfPath.isNotEmpty) 'localPdfPath': localPdfPath,
      };

  factory BookDownload.fromJson(Map m) => BookDownload(
        bookId: '${m['bookId'] ?? ''}',
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        savedMs: (m['savedMs'] as num?)?.toInt() ?? 0,
        localPdfPath: '${m['localPdfPath'] ?? ''}',
      );
}

class BookSearchHit {
  const BookSearchHit({required this.pageIndex, required this.pageLabel, required this.snippet});
  final int pageIndex;
  final String pageLabel;
  final String snippet;
}

String normalizeArabicSearch(String input) {
  return input
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .toLowerCase()
      .trim();
}

class BooksService extends ChangeNotifier {
  BooksService._();
  static final BooksService instance = BooksService._();
  static const _channel = MethodChannel('mihrab/platform');

  bool _loaded = false;
  bool get ready => _loaded;
  List<ReadableBook> _books = const [];
  final Map<String, BookProgress> _progress = {};
  final List<BookList> _lists = [];
  final List<BookNote> _notes = [];
  final Map<String, BookDownload> _downloads = {};
  final Map<String, String> _localPdfs = {};

  // Reader appearance settings (persisted)
  BookFontFamily fontFamily = BookFontFamily.amiri;
  BookPaperTheme paperTheme = BookPaperTheme.ivory;
  /// Books are read as their original PDF only.
  BookSourceFormat get sourceFormat => BookSourceFormat.pdf;
  BookLayoutMode layoutMode = BookLayoutMode.paged;

  File? _storeFile;
  Directory? _offlineDir;

  String? get flutterFontName => switch (fontFamily) {
        BookFontFamily.amiri => 'Amiri',
        BookFontFamily.ibmPlex => 'IBMPlexSansArabic',
        BookFontFamily.system => null,
      };

  /// Subtle metric compensation so switching fonts keeps visual text density uniform.
  double get fontMetricScale => switch (fontFamily) {
        BookFontFamily.amiri => 1.0,
        BookFontFamily.ibmPlex => 0.88,
        BookFontFamily.system => 0.90,
      };

  /// Developer mode (the app-wide switch in the lessons page) sees every book, hidden ones included.
  bool get _devSeesAll => LibraryService.instance.devIncludeRestricted;

  List<ReadableBook> get _visible => _devSeesAll ? _books : [for (final b in _books) if (!b.hidden) b];

  List<ReadableBook> booksForSection(String section) =>
      [for (final b in _visible) if (b.section == section) b];

  List<ReadableBook> get allBooks => _visible;

  ReadableBook? bookById(String id) {
    for (final b in _books) {
      if (b.id == id) return b;
    }
    return null;
  }

  BookProgress progressOf(String bookId) => _progress[bookId] ?? const BookProgress();

  int get listsCount => _lists.length;
  int get notesCount => _notes.length;
  int get downloadsCount => _downloads.length;
  int get favoritesCount => _progress.values.where((p) => p.favorite).length;

  List<BookList> get lists => List.unmodifiable(_lists);
  List<BookNote> get notes => List.unmodifiable(_notes);
  List<BookDownload> get downloads => _downloads.values.toList()
    ..sort((a, b) => b.savedMs.compareTo(a.savedMs));

  bool isInAnyList(String bookId) => _lists.any((l) => l.bookIds.contains(bookId));
  bool isDownloaded(String bookId) => _downloads.containsKey(bookId);
  String localPdfOf(String bookId) => _localPdfs[bookId] ?? _downloads[bookId]?.localPdfPath ?? '';

  List<BookNote> notesForBook(String bookId) =>
      _notes.where((n) => n.bookId == bookId).toList();

  double completionOf(ReadableBook book) {
    final p = _progress[book.id];
    if (p == null || p.lastOpenedMs == 0 || p.pageCount <= 0) return 0.0;
    final idx = p.pageIndex.clamp(0, p.pageCount - 1);
    return ((idx + 1) / p.pageCount).clamp(0.0, 1.0);
  }

  List<ReadableBook> continueReading({String section = 'mutun'}) {
    final items = booksForSection(section)
        .where((b) => (_progress[b.id]?.lastOpenedMs ?? 0) > 0)
        .toList()
      ..sort((a, b) => (_progress[b.id]?.lastOpenedMs ?? 0).compareTo(_progress[a.id]?.lastOpenedMs ?? 0));
    return items;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await _loadStore();
    final cached = await IslamHouseCatalog.loadCached(await _filesDir());
    _extra = await ExtraSources.load();
    _books = _merge(cached.books);
    _loaded = true;
    if (!_listeningDev) {
      _listeningDev = true;
      LibraryService.instance.addListener(_onDevMaybeChanged);
      _lastDev = _devSeesAll;
    }
    notifyListeners();
    if (cached.stale || _books.isEmpty) refreshCatalog();
  }

  List<ReadableBook> _extra = const [];

  /// Quranpedia tafsirs first, then IslamHouse.
  List<ReadableBook> _merge(List<ReadableBook> ih) => [..._extra, ...ih];

  /// Starts downloading a remote PDF in the background (detail sheet open), so reading starts faster.
  /// Only on an unmetered network: on a data plan nothing downloads before the user taps «read».
  Future<void> prefetchPdf(ReadableBook book) async {
    if (book.pdfUrl.isEmpty || !book.pdfUrl.startsWith('http') || localPdfOf(book.id).isNotEmpty) return;
    if (!await NetGuard.instance.freeToPrefetch(NetFeature.books)) return;
    _channel.invokeMethod<void>('pdfPrefetch', {'source': book.pdfUrl, 'cacheKey': book.id}).catchError((_) {});
  }

  bool _listeningDev = false;
  bool _lastDev = false;
  void _onDevMaybeChanged() {
    if (_devSeesAll == _lastDev) return;
    _lastDev = _devSeesAll;
    notifyListeners();
  }

  bool catalogLoading = false;
  String? catalogError;

  /// Downloads the IslamHouse Arabic book catalog again (all categories) and caches it on disk.
  /// Returns the number of visible books afterwards, or null if nothing could be fetched.
  Future<int?> refreshCatalog() async {
    if (catalogLoading) return null;
    catalogLoading = true;
    catalogError = null;
    notifyListeners();
    try {
      final fresh = await IslamHouseCatalog.fetchAndCache(await _filesDir());
      if (fresh.isNotEmpty) _books = _merge(fresh);
    } catch (e) {
      catalogError = '$e';
    }
    catalogLoading = false;
    notifyListeners();
    return catalogError == null ? _visible.length : null;
  }

  Future<String> _filesDir() async {
    try {
      return (await _channel.invokeMethod<String>('filesDir')) ?? Directory.systemTemp.path;
    } catch (_) {
      return Directory.systemTemp.path;
    }
  }

  Future<File> _getStoreFile() async {
    if (_storeFile != null) return _storeFile!;
    final dir = await _filesDir();
    return _storeFile = File('$dir/books-progress.json');
  }

  Future<Directory> _getOfflineDir() async {
    if (_offlineDir != null) return _offlineDir!;
    final dir = await _filesDir();
    final d = Directory('$dir/books_offline');
    if (!await d.exists()) await d.create(recursive: true);
    return _offlineDir = d;
  }

  Future<void> _loadStore() async {
    try {
      final f = await _getStoreFile();
      if (!await f.exists()) return;
      final map = jsonDecode(await f.readAsString());
      if (map is! Map) return;
      fontFamily = switch (map['fontFamily']) {
        'ibmPlex' => BookFontFamily.ibmPlex,
        'system' => BookFontFamily.system,
        _ => BookFontFamily.amiri,
      };
      if (map['layoutMode'] is String) {
        layoutMode = map['layoutMode'] == 'scroll' ? BookLayoutMode.scroll : BookLayoutMode.paged;
      }
      paperTheme = switch (map['paperTheme']) {
        'mihrab' => BookPaperTheme.mihrab,
        'dark' => BookPaperTheme.dark,
        _ => BookPaperTheme.ivory,
      };
      final prog = map['progress'];
      if (prog is Map) {
        _progress.clear();
        prog.forEach((k, v) {
          if (v is Map) _progress['$k'] = BookProgress.fromJson(v);
        });
      }
      final rawLists = map['lists'];
      if (rawLists is List) {
        _lists
          ..clear()
          ..addAll([for (final item in rawLists.whereType<Map>()) BookList.fromJson(item)]);
      }
      final rawNotes = map['notes'];
      if (rawNotes is List) {
        _notes
          ..clear()
          ..addAll([for (final item in rawNotes.whereType<Map>()) BookNote.fromJson(item)]);
      }
      final rawDl = map['downloads'];
      if (rawDl is Map) {
        _downloads.clear();
        rawDl.forEach((k, v) {
          if (v is Map) _downloads['$k'] = BookDownload.fromJson(v);
        });
      }
      final rawPdfs = map['localPdfs'];
      if (rawPdfs is Map) {
        _localPdfs.clear();
        rawPdfs.forEach((k, v) {
          if (v is String && v.isNotEmpty) _localPdfs['$k'] = v;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveStore() async {
    try {
      final f = await _getStoreFile();
      final payload = {
        'fontFamily': fontFamily.name,
        'layoutMode': layoutMode.name,
        'paperTheme': paperTheme.name,
        'progress': {for (final e in _progress.entries) e.key: e.value.toJson()},
        'lists': [for (final l in _lists) l.toJson()],
        'notes': [for (final n in _notes) n.toJson()],
        'downloads': {for (final e in _downloads.entries) e.key: e.value.toJson()},
        'localPdfs': _localPdfs,
      };
      await f.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  void updatePosition(String bookId, int pageIndex, double scrollFraction, {int? pageCount}) {
    final prev = progressOf(bookId);
    _progress[bookId] = prev.copyWith(
      pageIndex: pageIndex,
      pageCount: pageCount,
      scrollFraction: scrollFraction.clamp(0.0, 1.0),
      lastOpenedMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    _saveStore();
  }

  void toggleFavorite(String bookId) {
    final prev = progressOf(bookId);
    _progress[bookId] = prev.copyWith(favorite: !prev.favorite);
    notifyListeners();
    _saveStore();
  }

  // --- Custom Reading Lists ("القوائم") ---
  String createList(String name) {
    final clean = name.trim();
    final id = 'bl_${DateTime.now().millisecondsSinceEpoch}';
    _lists.insert(
      0,
      BookList(id: id, name: clean, bookIds: const [], createdMs: DateTime.now().millisecondsSinceEpoch),
    );
    notifyListeners();
    _saveStore();
    return id;
  }

  void renameList(String listId, String newName) {
    final idx = _lists.indexWhere((l) => l.id == listId);
    if (idx < 0) return;
    _lists[idx] = _lists[idx].copyWith(name: newName.trim());
    notifyListeners();
    _saveStore();
  }

  void deleteList(String listId) {
    _lists.removeWhere((l) => l.id == listId);
    notifyListeners();
    _saveStore();
  }

  void toggleBookInList(String listId, String bookId) {
    final idx = _lists.indexWhere((l) => l.id == listId);
    if (idx < 0) return;
    final current = List<String>.from(_lists[idx].bookIds);
    if (current.contains(bookId)) {
      current.remove(bookId);
    } else {
      current.add(bookId);
    }
    _lists[idx] = _lists[idx].copyWith(bookIds: current);
    notifyListeners();
    _saveStore();
  }

  // --- Book Notes / Fawaid ("الفوائد") ---
  void addNote({
    required ReadableBook book,
    required int pageIndex,
    required String text,
  }) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final printed = pageIndex < book.pages.length ? book.pages[pageIndex].number : pageIndex + 1;
    final label = 'ص $printed • ${book.headingForPage(pageIndex)}';
    _notes.insert(
      0,
      BookNote(
        id: 'bn_${DateTime.now().millisecondsSinceEpoch}',
        bookId: book.id,
        bookTitle: book.title,
        pageIndex: pageIndex,
        pageLabel: label,
        text: clean,
        createdMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    notifyListeners();
    _saveStore();
  }

  void deleteNote(String noteId) {
    _notes.removeWhere((n) => n.id == noteId);
    notifyListeners();
    _saveStore();
  }

  // --- Offline Downloads ("التنزيلات") ---
  Future<void> downloadBook(ReadableBook book) async {
    final dir = await _getOfflineDir();
    final outFile = File('${dir.path}/${book.id}.json');
    final encoded = utf8.encode(jsonEncode(book.toJson()));
    await outFile.writeAsBytes(encoded, flush: true);
    _downloads[book.id] = BookDownload(
      bookId: book.id,
      bytes: encoded.length,
      savedMs: DateTime.now().millisecondsSinceEpoch,
      localPdfPath: _localPdfs[book.id] ?? '',
    );
    notifyListeners();
    await _saveStore();
  }

  Future<void> removeDownload(String bookId) async {
    try {
      final dir = await _getOfflineDir();
      final outFile = File('${dir.path}/$bookId.json');
      if (await outFile.exists()) await outFile.delete();
    } catch (_) {}
    _downloads.remove(bookId);
    notifyListeners();
    await _saveStore();
  }

  void attachLocalPdf(String bookId, String path) {
    _localPdfs[bookId] = path;
    final dl = _downloads[bookId];
    if (dl != null) {
      _downloads[bookId] = BookDownload(
        bookId: dl.bookId,
        bytes: dl.bytes,
        savedMs: dl.savedMs,
        localPdfPath: path,
      );
    }
    notifyListeners();
    _saveStore();
  }

  /// The PDF size IslamHouse reports ("2.46 MB", "820 KB"), or null.
  static int? sizeBytes(String label) {
    final m = RegExp(r'([\d.]+)\s*(KB|MB|GB)', caseSensitive: false).firstMatch(label);
    final v = double.tryParse(m?.group(1) ?? '');
    if (m == null || v == null) return null;
    final unit = m.group(2)!.toUpperCase();
    return (v * (unit == 'GB' ? 1 << 30 : unit == 'MB' ? 1 << 20 : 1 << 10)).round();
  }

  /// Whether the remote PDF of [bookId] is already in the reader's cache (no download needed).
  Future<bool> pdfCached(String bookId) async {
    final dir = await _channel.invokeMethod<String>('cacheDirPath');
    final name = bookId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final f = File('$dir/books_pdf/$name.pdf');
    return await f.exists() && await f.length() > 0;
  }

  // --- Native Direct PDF Reader bridge ---
  Future<({String path, int pageCount, int bytes})?> openPdf(String source, {String? cacheKey}) async {
    final res = await _channel.invokeMapMethod<String, dynamic>('pdfOpen', {
      'source': source,
      'cacheKey': ?cacheKey,
    });
    if (res == null) return null;
    return (
      path: '${res['path'] ?? ''}',
      pageCount: (res['pageCount'] as num?)?.toInt() ?? 0,
      bytes: (res['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  Future<Uint8List?> renderPdfPage(String path, int pageIndex, int widthPx) async {
    return _channel.invokeMethod<Uint8List>('pdfRenderPage', {
      'path': path,
      'pageIndex': pageIndex,
      'widthPx': widthPx,
    });
  }

  Future<void> closePdf() async {
    try {
      await _channel.invokeMethod<void>('pdfClose');
    } catch (_) {}
  }

  Future<String?> pickPdfFile() async {
    try {
      return await _channel.invokeMethod<String>('pickPdfFile');
    } catch (_) {
      return null;
    }
  }

  void updateReaderSettings({
    BookFontFamily? newFontFamily,
    BookPaperTheme? newPaperTheme,
    BookSourceFormat? newSourceFormat,
    BookLayoutMode? newLayoutMode,
  }) {
    if (newFontFamily != null) fontFamily = newFontFamily;
    if (newPaperTheme != null) paperTheme = newPaperTheme;
    if (newLayoutMode != null) layoutMode = newLayoutMode;
    notifyListeners();
    _saveStore();
  }

  /// Searches inside a book ignoring Arabic diacritics and hamza variations.
  List<BookSearchHit> searchInsideBook(ReadableBook book, String query) {
    final q = normalizeArabicSearch(query);
    if (q.isEmpty) return const [];
    final hits = <BookSearchHit>[];
    for (var i = 0; i < book.pages.length; i++) {
      final pg = book.pages[i];
      for (final para in pg.paragraphs) {
        if (normalizeArabicSearch(plainBookText(para)).contains(q)) {
          hits.add(BookSearchHit(
            pageIndex: i,
            pageLabel: 'ص ${pg.number} • ${book.headingForPage(i)}',
            snippet: plainBookText(para),
          ));
          break;
        }
      }
    }
    return hits;
  }

  /// Other visible books by the same author (IslamHouse author id).
  List<ReadableBook> moreByAuthor(ReadableBook book, {int max = 12}) {
    if (book.authorId == 0) return const [];
    return [for (final b in _visible) if (b.authorId == book.authorId && b.id != book.id) b].take(max).toList();
  }

  static final RegExp _sharhPrefix =
      RegExp(r'^(شرح|تعليقات? على|حاشيه على|التعليق على|تيسير|مختصر شرح|الشرح المختصر على|شرح متن|متن)\s+');

  /// Audio explanations of this exact book. IslamHouse audio has no "explained book's author" field, so
  /// the title must be the book's own title (after "شرح …") and may only be followed by the speaker or a
  /// part number — «العقيدة الصحيحة وما يضادها» does not match «العقيدة الصحيحة».
  List<LibrarySeries> relatedAudioSeries(ReadableBook book) {
    final lib = LibraryService.instance;
    if (lib.series.isEmpty) return const [];
    final core = normalizeArabicSearch(book.title).trim().replaceAll(_sharhPrefix, '').trim();
    if (core.length < 5) return const [];
    final tail = RegExp(r'^($|ل\S|للشيخ|للامام|للعلامه|\-|–|\(|\[|\d|الدرس|الجزء|ج\s|المجلس|الشريط|\|)');
    final out = <LibrarySeries>[];
    for (final s in lib.series.values) {
      final t = normalizeArabicSearch(s.displayTitle).trim().replaceAll(_sharhPrefix, '').trim();
      if (!t.startsWith(core)) continue;
      final rest = t.substring(core.length).trim();
      if (tail.hasMatch(rest) || (book.authorId != 0 && s.authorId == book.authorId)) out.add(s);
    }
    out.sort((a, b) => b.chapters.length.compareTo(a.chapters.length));
    return out;
  }

  /// Books whose title is a sharh/hashiya of this book, or the matn this book explains.
  List<ReadableBook> matnAndShuruh(ReadableBook book, {int max = 8}) {
    final strip = RegExp(r'^(شرح|تعليقات? على|حاشيه على|التعليق على|تيسير)\s+');
    final mine = normalizeArabicSearch(book.title).trim();
    final core = mine.replaceAll(strip, '').trim();
    if (core.length < 6) return const [];
    final out = <ReadableBook>[];
    for (final b in _visible) {
      if (b.id == book.id) continue;
      final t = normalizeArabicSearch(b.title).trim();
      final tCore = t.replaceAll(strip, '').trim();
      if (tCore == core || (t != tCore && t.contains(core)) || (mine != core && t == core)) out.add(b);
      if (out.length >= max) break;
    }
    return out;
  }

  LibrarySeries? findMatchingAudioSeries(ReadableBook book) {
    if (!book.hasAudio || book.audioKeywords.isEmpty) return null;
    final lib = LibraryService.instance;
    if (lib.series.isEmpty) return null;
    for (final s in lib.series.values) {
      final hay = normalizeArabicSearch('${s.displayTitle} ${s.title}');
      for (final kw in book.audioKeywords) {
        if (hay.contains(normalizeArabicSearch(kw))) return s;
      }
    }
    return null;
  }
}
