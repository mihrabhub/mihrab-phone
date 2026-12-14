// IslamHouse Arabic book catalog (PDF only), fetched online and cached on disk.
//
// Visibility rules (regular users; developer mode sees everything):
// - Strict fields (العقيدة > القرآن/التفسير > الفقه > الحديث) need an approved author.
// - Other fields are not filtered by author.
// - For now the whole catalog stays hidden from users ([kBooksOpenToUsers] = false) until the
//   list of available books has been reviewed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'books_service.dart';

/// Master switch: false = regular users see no books yet.
const bool kBooksOpenToUsers = true;

/// Author tiers for the strict fields (IDs checked against IslamHouse author data).
/// 1) Fully accepted: classical scholars, senior contemporary imams, selected sheikhs,
///    refuters of doubts, and known institutions.
const Set<int> kApprovedAuthorIds = {
  // Classical and later scholars
  6818, 70848, 140677, 140680, 140681, 8052, 140686, 140687, 6948, 6926, 7665, 6785, 8025,
  184630, 145160, 2828517, 8058, 144865, 279016, 348308, 2824351, 348312, 2818465, 454140,
  2821809, 2821741, 2826032, 2826029, 61632, 260908, 7354, 48648, 253179,
  // Senior contemporary imams and muftis
  6865, 6842, 7585, 6829, 7180, 7841, 8315, 8056, 8335, 7668, 192851, 6971, 8036, 8033, 8318,
  57806, 401643, 8113, 8158, 70850, 77384, 2827832, 205558, 8013, 6827, 8437, 8399, 386801,
  7992, 172276,
  // Selected sheikhs: الحويني، ماهر الفحل، العصيمي، عبد الرزاق البدر، الهلالي، السعيدان، الخميس، محمد الشويعر
  // (عبد السلام الشويعر has no book in the catalog yet; add his ID when one appears.)
  8048, 111274, 8403, 7737, 7847, 291718, 6919, 7770,
  // Refuting doubts
  2827797, 156169,
  // Institutions: مجمع الملك فهد، جامعة الإمام، مركز التميز البحثي، دار القاسم، دار ابن خزيمة، قناة زاد
  8722, 2828273, 2828231, 180856, 186064, 2827761,
  // Second pass — classical: ابن كثير، الذهبي، ابن أبي العز، ابن أبي شيبة، حمد بن معمر
  8042, 6914, 7616, 2826472, 2827682,
  // Second pass — senior scholars and trusted sheikhs
  7539, 7598, 7799, 7759, 2828248, 8319, 7553, 8350, 364293, 7652, 8474, 7853, 184698, 2827756,
  2826973, 810570, 332056, 60079, 142650, 7876, 7054, 79746, 8416, 2793692, 2827390, 144957,
  385562, 460340, 192827, 6907, 253168, 2827777, 90733, 8342, 166794,
  // Second pass — official bodies: رئاسة الحرمين، الدرر السنية، أوقاف وإفتاء الكويت
  2828566, 156098, 2801670, 2828257, 2828028,
};

/// 2) Accepted pending review: their hadith and fiqh books are shown; aqeedah and tafsir wait for review.
const Set<int> kPendingReviewAuthorIds = {
  // Institutions pending review
  2828663, 8636, 2828466, 2826780, 2828098, 2828666, 8895,
  7261, 263698, 7601, 2827597, 7007, 57786, 8032, 44137, 2828073, 8345, 8479, 6942, 8316, 7193,
  582879, 261487, 107025, 8590, 7645, 2828510, 2827902, 401689, 65288, 144952, 8377, 2827096,
  387232, 285585, 430819, 354326, 401700, 394965, 116938, 258411, 2827455, 8624, 436572, 396768,
  8293, 443254,
  58116, // ناجي العرفج
  141368, // السيوطي: accepted in hadith/fiqh/history, not in aqeedah
};

/// Tool sciences only (lexicons, qira'at, indexes, atlases): shown only outside the four strict fields.
const Set<int> kToolsOnlyAuthorIds = {2824438, 353700, 141372, 384365, 2828448, 409664, 2808116};

/// 3) Excluded pending review: only their books outside the four strict fields are shown.
const Set<int> kExcludedReviewAuthorIds = {
  8418, 76618, 2800981, 191437, 116859,
  323297, 392078, 387186, 7916, 2828293, // السرجاني، الصاوي، المغراوي، الطنطاوي، المراكشي
};

/// 4) Fully excluded: hidden in every field, no exceptions.
const Set<int> kBannedAuthorIds = {
  185822, 141430, 2828470, 79543, 7364, 2828216, 439802,
  2808117, // شوقي أبو خليل
  // Anonymous / collective publishers
  2828628, 2828543, 2828447, 2828568, 2798885, 2828689, 179681,
};

const Set<String> kStrictFields = {'aqeedah', 'quran', 'fiqh', 'hadith'};

// Isolate jobs live outside fetchAndCache: a closure there captures its HttpClient, which cannot be sent to
// another isolate, and every page failed in release builds (the catalog stayed empty).
Future<Map> _decodeOff(String body) => Isolate.run(() => jsonDecode(body) as Map);
Future<String> _encodeOff(List<Map<String, Object?>> items) =>
    Isolate.run(() => jsonEncode({'savedMs': DateTime.now().millisecondsSinceEpoch, 'items': items}));

class IslamHouseCatalog {
  static const _ttl = Duration(hours: 24);

  // The category → field mapping lives in the crawler (books_catalog.py).

  static File _file(String dir) => File('$dir/books-islamhouse.json');

  static Future<({List<ReadableBook> books, bool stale})> loadCached(String dir) async {
    try {
      final f = _file(dir);
      if (!await f.exists()) return (books: const <ReadableBook>[], stale: true);
      final path = f.path;
      // Read + decode off the UI isolate: the cache is ~1400 books with descriptions.
      final m = await Isolate.run(() => jsonDecode(File(path).readAsStringSync()) as Map);
      final saved = (m['savedMs'] as num?)?.toInt() ?? 0;
      final items = ((m['items'] as List?) ?? const []).cast<Map>();
      final stale = DateTime.now().millisecondsSinceEpoch - saved > _ttl.inMilliseconds;
      return (books: [for (final it in items) _toBook(it)], stale: stale);
    } catch (_) {
      return (books: const <ReadableBook>[], stale: true);
    }
  }

  /// The trimmed catalog built daily by the crawler (mihrab-crawler/books_catalog.py): ~0.2 MB instead of
  /// ~26 MB from the IslamHouse API (which sends every author's biography with each book). Nothing about the
  /// user is sent. Changing it needs a new build.
  static const catalogUrl = 'https://raw.githubusercontent.com/mihrabhub/mihrab-crawler/main/books.json';

  static Future<List<ReadableBook>> fetchAndCache(String dir) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      Map? data;
      for (var attempt = 0; attempt < 3 && data == null; attempt++) {
        try {
          final req = await client.getUrl(Uri.parse(catalogUrl));
          req.headers.set(HttpHeaders.userAgentHeader, 'Mihrab/1.0');
          final res = await req.close().timeout(const Duration(seconds: 40));
          if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
          data = await _decodeOff(await res.transform(utf8.decoder).join());
        } catch (_) {
          if (attempt == 2) rethrow;
          await Future<void>.delayed(Duration(seconds: 2 + attempt * 3));
        }
      }
      if (data == null || data['v'] != 1) throw const HttpException('unknown catalog');
      final items = [for (final it in ((data['items'] as List?) ?? const []).cast<Map>()) it.cast<String, Object?>()];
      if (items.isEmpty) throw const HttpException('empty catalog');
      await _file(dir).writeAsString(await _encodeOff(items));
      return [for (final it in items) _toBook(it)];
    } finally {
      client.close(force: true);
    }
  }

  static bool isVisible(String field, int authorId) {
    if (!kBooksOpenToUsers) return false;
    if (kBannedAuthorIds.contains(authorId)) return false;
    // Default deny: an author nobody has classified is hidden in every field.
    if (kApprovedAuthorIds.contains(authorId)) return true;
    if (!kStrictFields.contains(field)) {
      return kPendingReviewAuthorIds.contains(authorId) ||
          kExcludedReviewAuthorIds.contains(authorId) ||
          kToolsOnlyAuthorIds.contains(authorId);
    }
    if (kPendingReviewAuthorIds.contains(authorId)) return field == 'hadith' || field == 'fiqh';
    return false;
  }

  static ReadableBook _toBook(Map it) {
    final field = '${it['field'] ?? 'general'}';
    final cat = kBookCategories.firstWhere((c) => c.id == field, orElse: () => kBookCategories.last);
    // The API sends ids as strings ("272777"); a num cast threw and emptied the whole catalog.
    final authorId = int.tryParse('${it['authorId'] ?? 0}') ?? 0;
    final author = '${it['author'] ?? ''}';
    return ReadableBook(
      id: 'ih_${it['id']}',
      section: 'mutun',
      lang: 'ar',
      title: '${it['title'] ?? ''}',
      author: author,
      authorShort: author,
      field: cat.id,
      fieldLabelAr: cat.ar,
      fieldLabelEn: cat.en,
      hasAudio: false,
      audioKeywords: const [],
      descriptionAr: '${it['desc'] ?? ''}',
      descriptionEn: '',
      pages: const [],
      toc: const [],
      publisher: 'IslamHouse',
      pdfUrl: '${it['pdf'] ?? ''}',
      authorId: authorId,
      sizeLabel: '${it['size'] ?? ''}',
      hidden: !isVisible(cat.id, authorId),
    );
  }
}
