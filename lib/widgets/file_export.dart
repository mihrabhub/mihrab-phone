// Exporting a file the user asked for (PDF, image, CSV): the format is chosen in one sheet, the file is saved
// straight into Downloads/Mihrab with no folder picker, and a sheet then offers to open or share it. A share sends
// the file itself, not plain text. Widgets are turned into images off screen (no preview step).
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import 'action_feedback.dart';

const _channel = MethodChannel('mihrab/platform');

enum ExportFormat { pdf, image, csv }

extension ExportFormatExt on ExportFormat {
  String get ext => switch (this) { ExportFormat.pdf => 'pdf', ExportFormat.image => 'png', ExportFormat.csv => 'csv' };
}

/// The format sheet. [share]: the sheet's title says share rather than save.
Future<ExportFormat?> pickExportFormat(BuildContext context, {bool share = false}) {
  final p = MihrabPalette.of(context);
  final i18n = MihrabI18n.of(context);
  Widget option(BuildContext ctx, ExportFormat f, IconData icon, String title, String sub) => ListTile(
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: p.accentPrimary.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: p.accentPrimary),
        ),
        title: Text(title, style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
        subtitle: Text(sub, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
        onTap: () => Navigator.pop(ctx, f),
      );
  return showModalBottomSheet<ExportFormat>(
    context: context,
    backgroundColor: p.bgSurfaceElevated,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(share ? i18n.tr('مشاركة بصيغة', 'Share as') : i18n.tr('حفظ بصيغة', 'Save as'),
                style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          option(ctx, ExportFormat.pdf, Icons.picture_as_pdf_outlined, 'PDF', i18n.tr('صفحة منسقة جاهزة للطباعة', 'A formatted page, ready to print')),
          option(ctx, ExportFormat.image, Icons.image_outlined, i18n.tr('صورة', 'Image'), i18n.tr('للإرسال في المحادثات', 'To send in chats')),
          option(ctx, ExportFormat.csv, Icons.table_chart_outlined, 'CSV', i18n.tr('للفتح في برامج الجداول', 'To open in spreadsheet apps')),
        ]),
      ),
    ),
  );
}

/// Draws [page] off screen at [size] and returns it as PNG.
Future<Uint8List> renderWidgetPng(BuildContext context, Widget page, Size size, {double pixelRatio = 3}) async {
  final key = GlobalKey();
  final overlay = Overlay.of(context, rootOverlay: true);
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -size.width - 400,
      top: 0,
      child: IgnorePointer(
        child: RepaintBoundary(
          key: key,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
            child: SizedBox.fromSize(size: size, child: page),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  } finally {
    entry.remove();
  }
}

/// A4 pages (each drawn as a PNG) into one PDF.
Future<Uint8List> pdfFromPages(List<Uint8List> pages) async {
  final pdf = await _channel.invokeMethod<Uint8List>('pdfFromImages', {'pages': pages});
  if (pdf == null) throw StateError('pdf');
  return pdf;
}

/// CSV text with a BOM, so spreadsheet apps read the Arabic as UTF-8.
Uint8List csvBytes(List<List<String>> rows) {
  String cell(String v) => v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
  final text = rows.map((r) => r.map(cell).join(',')).join('\r\n');
  return Uint8List.fromList(utf8.encode('﻿$text\r\n'));
}

/// Saves into Downloads/Mihrab, then offers to open or share the saved file.
Future<void> saveToDownloads(BuildContext context, String name, Uint8List bytes) async {
  final i18n = MihrabI18n.of(context);
  final uri = await _channel.invokeMethod<String>('saveDownload', {'name': name, 'bytes': bytes});
  if (!context.mounted) return;
  if (uri == null) {
    showMihrabFeedback(context, i18n.tr('تعذّر حفظ الملف.', 'Could not save the file.'));
    return;
  }
  final p = MihrabPalette.of(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: p.bgSurfaceElevated,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.check_circle_rounded, color: p.accentPrimary, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i18n.tr('حُفظ في التنزيلات', 'Saved to Downloads'),
                    style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('Download/Mihrab/$name', style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, minimumSize: const Size(0, 46)),
                onPressed: () {
                  Navigator.pop(ctx);
                  _channel.invokeMethod('openDownload', {'uri': uri, 'name': name});
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 19),
                label: Text(i18n.tr('فتح الملف', 'Open file')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: p.accentPrimary, minimumSize: const Size(0, 46), side: BorderSide(color: p.borderStrong)),
                onPressed: () {
                  Navigator.pop(ctx);
                  _channel.invokeMethod('shareFile', {'name': name, 'bytes': bytes});
                },
                icon: const Icon(Icons.share_outlined, size: 19),
                label: Text(i18n.tr('مشاركة', 'Share')),
              ),
            ),
          ]),
        ]),
      ),
    ),
  );
}

/// Shares the file itself.
Future<void> shareExportFile(BuildContext context, String name, Uint8List bytes) async {
  final ok = await _channel.invokeMethod<bool>('shareFile', {'name': name, 'bytes': bytes});
  if (ok != true && context.mounted) showMihrabFeedback(context, MihrabI18n.of(context).tr('تعذرت المشاركة.', 'Could not share.'));
}
