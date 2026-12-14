// Passwords of the money-log files. A file is sealed with a password the user picks once (AES-GCM, key from
// PBKDF2, all native in MihrabVault.kt). The passwords stay on the phone, sealed by an Android Keystore key, and are
// shown only after the phone's own lock (fingerprint or PIN). Old passwords are kept, so older files still open.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';

const _channel = MethodChannel('mihrab/platform');
const _key = 'zakatLogPasswords';

typedef SavedPassword = ({String password, DateTime at});

/// Newest first.
Future<List<SavedPassword>> savedPasswords() async {
  try {
    final raw = await _channel.invokeMethod<String>('vaultGet', {'name': _key});
    if (raw == null) return [];
    return [
      for (final e in jsonDecode(raw) as List)
        (password: '${e['p']}', at: DateTime.tryParse('${e['at']}') ?? DateTime.now()),
    ];
  } catch (_) {
    return [];
  }
}

Future<void> _addPassword(String password) async {
  final list = await savedPasswords();
  final next = [
    {'p': password, 'at': DateTime.now().toIso8601String()},
    for (final e in list)
      if (e.password != password) {'p': e.password, 'at': e.at.toIso8601String()},
  ];
  await _channel.invokeMethod('vaultPut', {'name': _key, 'value': jsonEncode(next)});
}

Future<String?> sealText(String text, String password) => _channel.invokeMethod<String>('vaultSeal', {'text': text, 'password': password});
Future<String?> openSealed(String sealed, String password) => _channel.invokeMethod<String>('vaultOpen', {'sealed': sealed, 'password': password});

/// The password for a new file: the current one, or a new one the user sets now.
Future<String?> currentOrNewPassword(BuildContext context) async {
  final list = await savedPasswords();
  if (list.isNotEmpty) return list.first.password;
  if (!context.mounted) return null;
  return setNewPassword(context);
}

/// 0 weak, 1 fair, 2 strong. At least 10 characters and not digits only.
int passwordStrength(String p) {
  if (p.length < 10 || RegExp(r'^\d+$').hasMatch(p)) return 0;
  final kinds = [RegExp(r'[a-zA-Z؀-ۿ]'), RegExp(r'\d'), RegExp(r'[^\w\s؀-ۿ]'), RegExp(r'\s')].where((r) => r.hasMatch(p)).length;
  return p.length >= 16 || (p.length >= 12 && kinds >= 2) ? 2 : 1;
}

Future<String?> setNewPassword(BuildContext context) async {
  final i18n = MihrabI18n.of(context);
  final a = TextEditingController(), b = TextEditingController();
  String? error;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final p = MihrabPalette.of(ctx);
      final s = passwordStrength(a.text);
      final colors = [const Color(0xFFE0605A), const Color(0xFFBA7517), const Color(0xFF3FA66B)];
      final names = [i18n.tr('ضعيفة', 'Weak'), i18n.tr('متوسطة', 'Fair'), i18n.tr('قوية', 'Strong')];
      return AlertDialog(
        title: Text(i18n.tr('كلمة مرور ملفات السجل', 'Log file password'), style: const TextStyle(fontSize: 17)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(i18n.tr('تُشفَّر بها ملفات السجل. تبقى في هاتفك، ويمكنك رؤيتها بالبصمة أو قفل الهاتف.', 'Seals your log files. It stays on your phone; you can view it with your fingerprint or lock.'),
                style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5)),
            const SizedBox(height: 10),
            TextField(controller: a, obscureText: true, onChanged: (_) => set(() => error = null), decoration: InputDecoration(labelText: i18n.tr('كلمة المرور', 'Password'))),
            const SizedBox(height: 6),
            if (a.text.isNotEmpty)
              Row(children: [
                Expanded(child: LinearProgressIndicator(value: (s + 1) / 3, color: colors[s], backgroundColor: p.borderSubtle, minHeight: 4)),
                const SizedBox(width: 8),
                Text(names[s], style: TextStyle(color: colors[s], fontSize: 12)),
              ]),
            TextField(controller: b, obscureText: true, onChanged: (_) => set(() => error = null), decoration: InputDecoration(labelText: i18n.tr('أعدها للتأكيد', 'Repeat it'))),
            const SizedBox(height: 8),
            Text(i18n.tr('10 أحرف على الأقل، وليست أرقامًا فقط. العبارة الطويلة أقوى وأسهل حفظًا.', 'At least 10 characters, not digits only. A long phrase is stronger and easier to remember.'),
                style: TextStyle(color: p.textSecondary, fontSize: 12)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(error!, style: const TextStyle(color: Color(0xFFE0605A), fontSize: 12.5))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(i18n.tr('إلغاء', 'Cancel'))),
          TextButton(
            onPressed: () {
              if (passwordStrength(a.text) == 0) return set(() => error = i18n.tr('كلمة المرور قصيرة أو أرقام فقط.', 'Too short, or digits only.'));
              if (a.text != b.text) return set(() => error = i18n.tr('الكلمتان مختلفتان.', 'The two do not match.'));
              Navigator.pop(ctx, true);
            },
            child: Text(i18n.tr('حفظ', 'Save')),
          ),
        ],
      );
    }),
  );
  if (ok != true) return null;
  await _addPassword(a.text);
  return a.text;
}

/// Asks for the password of a file that none of the saved ones opens.
Future<String?> askPassword(BuildContext context) {
  final i18n = MihrabI18n.of(context);
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(i18n.tr('كلمة مرور الملف', 'File password'), style: const TextStyle(fontSize: 17)),
      content: TextField(controller: c, obscureText: true, autofocus: true, decoration: InputDecoration(labelText: i18n.tr('كلمة المرور', 'Password'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(i18n.tr('إلغاء', 'Cancel'))),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(i18n.tr('فتح', 'Open'))),
      ],
    ),
  );
}

/// The saved passwords. Reached only from inside the money log, which already asked the phone's lock.
Future<void> openPasswordsSheet(BuildContext context) async {
  final i18n = MihrabI18n.of(context);
  var list = await savedPasswords();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final p = MihrabPalette.of(ctx);
      return Container(
        decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.of(ctx).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 10),
          Text(i18n.tr('كلمات مرور ملفات السجل', 'Log file passwords'), style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
          Text(i18n.tr('إن كان النسخ الاحتياطي من Google مفعّلًا في هاتفك وله قفل، تنتقل مع نسختك المشفّرة إلى هاتفك الجديد. وإلا فدوّنها قبل تغيير الهاتف.', 'If Google backup is on and your phone has a lock, they move with your encrypted backup to a new phone. Otherwise write them down before changing phones.'),
              style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
          if (list.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(i18n.tr('لم تحفظ ملفًا بعد.', 'No file saved yet.'), style: TextStyle(color: p.textSecondary))),
          for (var i = 0; i < list.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SelectableText(list[i].password, style: TextStyle(color: p.textPrimary, fontSize: 15)),
                      Text(
                        '${i == 0 ? i18n.tr('الحالية', 'Current') : i18n.tr('سابقة', 'Earlier')} · ${list[i].at.year}/${list[i].at.month}/${list[i].at.day}',
                        style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                      ),
                    ]),
                  ),
                  IconButton(
                    tooltip: i18n.tr('نسخ', 'Copy'),
                    icon: Icon(Icons.copy_rounded, size: 18, color: p.textSecondary),
                    onPressed: () => Clipboard.setData(ClipboardData(text: list[i].password)),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () async {
              if (await setNewPassword(ctx) != null) {
                list = await savedPasswords();
                set(() {});
              }
            },
            child: Text(list.isEmpty ? i18n.tr('اختر كلمة مرور', 'Choose a password') : i18n.tr('تغيير كلمة المرور', 'Change the password')),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(i18n.tr('الملفات القديمة تبقى بكلمتها القديمة، وتُحفظ هنا لتفتحها.', 'Older files keep their old password; it stays here so they still open.'),
                style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
          ),
        ]),
      );
    }),
  );
}
