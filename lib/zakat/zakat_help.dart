// "What goes here?": one short window per calculator section, so the user enters each amount in the right place.
// Every line here must match what the engine computes (zakat_engine.dart) and the sourced rules (docs/zakat-rules.json).
import 'package:material_ui/material_ui.dart';

import '../core/net_guard.dart' show NetDialogStyle;
import '../i18n.dart';
import '../theme.dart';
import '../widgets/mihrab_alert_dialog.dart';

class _Help {
  const _Help(this.title, this.yes, this.no, this.tips);
  final String title;
  final String yes, no;
  final List<String> tips;
}

_Help? _helpFor(MihrabI18n i18n, String id) => switch (id) {
      'cash' => _Help(
          i18n.tr('ماذا أُدخل في النقود؟', 'What goes in Money?'),
          i18n.tr('النقد الذي معك، وأرصدة حساباتك، ومحافظك الإلكترونية. والعملات الأجنبية بزر «مبلغ بعملة أخرى».', 'Cash with you, bank balances and e-wallets. Foreign currency goes under “Amount in another currency”.'),
          i18n.tr('مال مشروعك: في «نقود المشروع». ومال أقرضته لأحد: في «أموال لك عند الناس».', 'Business money: under “Business money”. Money you lent: under “Money people owe you”.'),
          [i18n.tr('أدخل الرصيد يوم حسابك، لا متوسط الشهر.', 'Enter the balance on the day you calculate, not a monthly average.'), i18n.tr('لا تُدخل المبلغ نفسه في قسمين.', 'Do not enter the same amount in two sections.')],
        ),
      'metals' => _Help(
          i18n.tr('ماذا أُدخل في الذهب والفضة؟', 'What goes in Gold and silver?'),
          i18n.tr('الحلي، والسبائك، والجنيهات الذهبية، وأواني الذهب والفضة.', 'Jewelry, bars, gold coins, and gold or silver vessels.'),
          i18n.tr('ذهب تبيعه في محلك: أدخله في «البضاعة» بسعر بيعه.', 'Gold you sell in your shop: enter it under “Goods” at its selling price.'),
          [
            i18n.tr('«ألبسه أو أعيره»: ما تلبسه ولو نادرًا، وما تعيره، والمكسور الذي تنوي إصلاحه دون صهر.', '“I wear or lend it”: what you wear, even rarely, what you lend, and broken pieces you mean to fix without melting.'),
            i18n.tr('«أدّخره»: السبائك، والأواني، وما تحفظه مالًا للحاجة، والمكسور الذي يحتاج صهرًا.', '“I keep it as savings”: bars, vessels, what you keep as money for later, and broken pieces that need melting.'),
            i18n.tr('الوزن: وزن الذهب أو الفضة دون الأحجار والفصوص، تجده في فاتورة الصائغ.', 'Weight: the gold or silver only, without stones. It is on the jeweller’s invoice.'),
          ],
        ),
      'recv' => _Help(
          i18n.tr('ماذا أُدخل في أموالك عند الناس؟', 'What goes in Money people owe you?'),
          i18n.tr('قرض أعطيته، وثمن بيع لم تقبضه، وكل مبلغ لك عند شخص.', 'A loan you gave, a sale price not yet paid, any sum a person owes you.'),
          i18n.tr('ديون زبائن مشروعك: في «ديون المشروع عند الزبائن».', 'What your business customers owe: under “Customers owe the business”.'),
          [i18n.tr('اجعل لكل مدين بطاقة، واختر حاله بصدق: من يعترف ويستطيع السداد، أو من يعجز أو يماطل أو ينكر. فالحكم يختلف بينهما.', 'One card per debtor, and choose their state honestly: one who admits and can pay, or one who cannot pay, delays or denies. The ruling differs.')],
        ),
      'pay' => _Help(
          i18n.tr('ماذا أُدخل في ديونك؟', 'What goes in Your debts?'),
          i18n.tr('ما عليك للناس: قرض، أو ثمن لم تدفعه، أو أقساط.', 'What you owe people: a loan, an unpaid price, installments.'),
          i18n.tr('ديون مشروعك: في «ديون على المشروع».', 'Your business debts: under “Business debts”.'),
          [i18n.tr('لا يُخصم الدين في كل المذاهب والبلدان. الحاسبة تطبّق اختيارك، وتخبرك إن لم يُخصم.', 'Debts are not deducted in every madhhab and country. The calculator follows your choice and tells you when they are not.')],
        ),
      'invest' => _Help(
          i18n.tr('ماذا أُدخل في الاستثمارات؟', 'What goes in Investments?'),
          i18n.tr('قيمة الأسهم التي تتاجر بها، وما بقي معك من إيجار عقارك، والزكاة التي اقتطعتها منك جهة رسمية.', 'Shares you trade, rent from your property still with you, and zakat an official body took from you.'),
          i18n.tr('العقار نفسه، وسيارتك، وأثاثك: لا زكاة فيها. والأسهم التي تحتفظ بها للأرباح: لا تحسبها الحاسبة بعد.', 'The property itself, your car and furniture: no zakat on them. Shares you hold for dividends: not computed yet.'),
          [i18n.tr('أدخل قيمة الأسهم بسعر السوق اليوم، لا بسعر شرائها.', 'Enter the shares at today’s market price, not what you paid.')],
        ),
      'stock' => _Help(
          i18n.tr('ماذا أُدخل في البضاعة؟', 'What goes in Goods?'),
          i18n.tr('ما اشتريته بنية بيعه، ومنه الذهب الذي تبيعه.', 'What you bought to sell, including gold you sell.'),
          i18n.tr('المحل، والآلات، والسيارة، والأثاث. وما ورثته أو وُهب لك.', 'The shop, machines, car and furniture, and what you inherited or were given.'),
          [
            i18n.tr('قيمتها لو بعتها كلها اليوم بسعر السوق.', 'What it would fetch if you sold it all today at market price.'),
            // Goods become trade goods only when bought with the intent to sell (formulas 14, all four madhhabs).
            i18n.tr('أدخل فقط ما اشتريته بنية بيعه، لا ما ورثته، ولا ما اشتريته لنفسك ثم نويت بيعه، ولا ما وُهب لك.', 'Enter only goods you bought to sell, not what you inherited, bought for yourself and later meant to sell, or were given.'),
          ],
        ),
      'bcash' => _Help(
          i18n.tr('ماذا أُدخل في نقود المشروع؟', 'What goes in Business money?'),
          i18n.tr('صندوق المحل، وحسابات المشروع.', 'The shop till and the business accounts.'),
          i18n.tr('مالك الشخصي: في «النقود».', 'Your personal money: under “Money”.'),
          [i18n.tr('لا تُدخل المبلغ نفسه في قسمين.', 'Do not enter the same amount in two sections.')],
        ),
      'brecv' => _Help(
          i18n.tr('ماذا أُدخل في ديون الزبائن؟', 'What goes in Customers owe the business?'),
          i18n.tr('فواتير لم يدفعها زبائنك بعد.', 'Invoices your customers have not paid yet.'),
          i18n.tr('ما لك أنت شخصيًّا عند الناس: في «أموال لك عند الناس».', 'What people owe you personally: under “Money people owe you”.'),
          [i18n.tr('أدخل ما ترجو تحصيله فقط، واترك الديون الميؤوس منها.', 'Enter only what you expect to collect; leave out hopeless debts.')],
        ),
      'bpay' => _Help(
          i18n.tr('ماذا أُدخل في ديون المشروع؟', 'What goes in Business debts?'),
          i18n.tr('ما على المشروع للمورّدين، والأقساط والأجور المستحقة.', 'What the business owes suppliers, and installments and wages due.'),
          i18n.tr('ديونك الشخصية: في «ديون عليك».', 'Your personal debts: under “Your debts”.'),
          [i18n.tr('لا يُخصم الدين في كل المذاهب والبلدان. الحاسبة تطبّق اختيارك.', 'Debts are not deducted in every madhhab and country. The calculator follows your choice.')],
        ),
      _ => null,
    };

bool hasZakatHelp(String id) => const {'cash', 'metals', 'recv', 'pay', 'invest', 'stock', 'bcash', 'brecv', 'bpay'}.contains(id);

/// The small pill next to a section title.
Widget zakatHelpChip(BuildContext context, MihrabPalette p, String id) {
  final i18n = MihrabI18n.of(context);
  return InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: () => showZakatHelp(context, id),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: p.accentPrimary.withValues(alpha: .45))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.help_outline, size: 14, color: p.accentPrimary),
        const SizedBox(width: 4),
        Text(i18n.tr('ماذا أُدخل هنا؟', 'What goes here?'), style: TextStyle(color: p.accentPrimary, fontSize: 11.5)),
      ]),
    ),
  );
}

Future<void> showZakatHelp(BuildContext context, String id) {
  final i18n = MihrabI18n.of(context);
  final h = _helpFor(i18n, id)!;
  final s = NetDialogStyle.of(MihrabPalette.of(context));
  Widget group(IconData icon, Color c, String head, List<String> lines) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(width: 6),
            Text(head, style: TextStyle(fontFamily: kFontUi, color: c, fontSize: 14, fontWeight: FontWeight.w700)),
          ]),
          for (final l in lines)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, top: 3),
              child: Text(l, style: TextStyle(color: s.ink, fontSize: 13.5, height: 1.6)),
            ),
        ]),
      );
  return showDialog<void>(
    context: context,
    builder: (ctx) => MihrabAlertFrame(
      style: s,
      tone: MihrabAlertTone.info,
      icon: Icons.help_outline,
      title: h.title,
      body: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              group(Icons.check_circle_outline, s.accent, i18n.tr('يدخل هنا', 'Goes here'), [h.yes]),
              group(Icons.do_not_disturb_on_outlined, mihrabAlertColor(s, MihrabAlertTone.sensitive), i18n.tr('لا تُدخله هنا', 'Not here'), [h.no]),
              group(Icons.lightbulb_outline, mihrabAlertColor(s, MihrabAlertTone.warning), i18n.tr('انتبه', 'Note'), h.tips),
            ]),
          ),
        ),
      ],
      actions: [mihrabAlertPrimary(s, i18n.tr('فهمت', 'Got it'), () => Navigator.pop(ctx))],
    ),
  );
}
