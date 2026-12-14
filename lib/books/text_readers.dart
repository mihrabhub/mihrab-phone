// Opens OpenITI texts and Quranpedia tafsirs in the same formatted reader as the other books
// (fixed page frame, running header, page number footer, paper themes — no scrolling inside a page).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import 'book_reader_screen.dart';
import 'books_service.dart';
import 'extra_sources.dart';

class GeneratedBookScreen extends StatefulWidget {
  const GeneratedBookScreen({super.key, required this.book, this.initialPage = 0});
  final ReadableBook book;
  final int initialPage;
  @override
  State<GeneratedBookScreen> createState() => _GeneratedBookScreenState();
}

class _GeneratedBookScreenState extends State<GeneratedBookScreen> {
  GeneratedBook? _gen;
  int _version = 0;
  double _progress = -1;
  String? _error;
  StreamSubscription<GeneratedBook>? _sub;

  @override
  void initState() {
    super.initState();
    void onProgress(double v) {
      if (mounted) setState(() => _progress = v);
    }

    if (isTafsirBook(widget.book)) {
      ExtraSources.openTafsir(widget.book, onProgress).then(_show, onError: _fail);
    } else {
      _sub = ExtraSources.openText(widget.book, onProgress).listen(_show, onError: _fail);
    }
  }

  void _show(GeneratedBook g) {
    if (!mounted) return;
    setState(() {
      _gen = g;
      _version++;
    });
  }

  void _fail(Object e) {
    if (mounted && _gen == null) setState(() => _error = '$e');
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = _gen;
    if (g != null && g.pages.isNotEmpty) {
      // When the full book replaces the first pages, the reader reopens on the page being read.
      final page = _version == 1 ? widget.initialPage : BooksService.instance.progressOf(widget.book.id).pageIndex;
      return BookReaderScreen(
        key: ValueKey('gen_$_version'),
        book: widget.book.withPages(g.pages, g.toc),
        initialPage: page.clamp(0, g.pages.length - 1),
      );
    }
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(backgroundColor: p.bgPrimary, foregroundColor: p.textPrimary, elevation: 0),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.book.title, textAlign: TextAlign.center, style: mihrabDisplayStyle(context, fontSize: 20, color: p.textPrimary)),
              const SizedBox(height: 20),
              if (_error != null)
                Text(i18n.tr('تعذّر تحميل الكتاب. تحقق من الاتصال ثم أعد المحاولة.', 'Could not load the book.'),
                    textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary))
              else ...[
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    value: _progress >= 0 ? _progress : null,
                    color: p.accentPrimary,
                    backgroundColor: p.borderSubtle,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isTafsirBook(widget.book)
                      ? i18n.tr('يُنزَّل التفسير مرة واحدة ثم يُفتح دون انتظار', 'Downloading once; later opens are instant')
                      : i18n.tr('تُعرض الصفحات الأولى فور وصولها', 'First pages show as soon as they arrive'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
