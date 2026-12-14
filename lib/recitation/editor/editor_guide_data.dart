// Command guide topics, examples, and multilingual copy ported from
// mihrab-phone/src/ui/recitation.js (guideV2, guideUiCopy, helpPages, wordsForTools).

class GuideExample {
  const GuideExample({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.code,
    required this.noteAr,
    required this.noteEn,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final String code;
  final String noteAr;
  final String noteEn;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String note(bool isAr) => isAr ? noteAr : noteEn;
}

class GuideTopic {
  const GuideTopic({
    required this.id,
    required this.iconSvg,
    required this.titleAr,
    required this.titleEn,
    required this.introAr,
    required this.introEn,
    required this.examples,
  });

  final String id;
  final String iconSvg;
  final String titleAr;
  final String titleEn;
  final String introAr;
  final String introEn;
  final List<GuideExample> examples;

  String title(bool isAr) => isAr ? titleAr : titleEn;
  String intro(bool isAr) => isAr ? introAr : introEn;
}

class GuidePillar {
  const GuidePillar({
    required this.iconSvg,
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
    required this.bodyEn,
  });

  final String iconSvg;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;

  String title(bool isAr) => isAr ? titleAr : titleEn;
  String body(bool isAr) => isAr ? bodyAr : bodyEn;
}

/// Quick examples surfaced in the editor's collapsible Examples drawer.
class QuickDslExample {
  const QuickDslExample({
    required this.labelAr,
    required this.labelEn,
    required this.code,
    required this.descriptionAr,
    required this.descriptionEn,
  });

  final String labelAr;
  final String labelEn;
  final String code;
  final String descriptionAr;
  final String descriptionEn;

  String label(bool isAr) => isAr ? labelAr : labelEn;
  String description(bool isAr) => isAr ? descriptionAr : descriptionEn;
}

const List<QuickDslExample> kQuickDslExamples = [
  QuickDslExample(
    labelAr: 'تكرار كل آية',
    labelEn: 'Repeat each ayah',
    code: 'repeat each all ayah = 3',
    descriptionAr: 'تُكرَّر كل آية في الورد ثلاث مرات.',
    descriptionEn: 'Repeat every ayah in the Wird three times.',
  ),
  QuickDslExample(
    labelAr: 'جلسة حفظ كاملة',
    labelEn: 'Full memorization session',
    code: 'start surah 1 ayah 1\n'
        'end surah 1 ayah 10\n'
        'set speed = 0.9\n'
        'repeat each all ayah pause reply 1s = 3\n'
        'repeat ayah 5 = 5',
    descriptionAr: 'الآيات 1–10 مع وقفة ثانية بين التكرارات وسرعة هادئة.',
    descriptionEn: 'Ayahs 1–10 with a 1s replay pause and calmer speed.',
  ),
  QuickDslExample(
    labelAr: 'تكرار صفحة مع وقفة',
    labelEn: 'Page with pause',
    code: 'repeat page 1 = 3\npause reply page 1 = 2s',
    descriptionAr: 'تُعاد الصفحة الأولى ثلاث مرات مع ثانيتين بين الدورات.',
    descriptionEn: 'Repeat page 1 three times with 2s between passes.',
  ),
  QuickDslExample(
    labelAr: 'تكرار تلقائي بحسب الطول',
    labelEn: 'Auto repeat by length',
    code: 'automatic repeat ayah 4',
    descriptionAr: 'يتكيّف عدد التكرار مع طول كل آية حتى سقف 4.',
    descriptionEn: 'Adapt repeat count to ayah length up to cap 4.',
  ),
  QuickDslExample(
    labelAr: 'بلوك صفحة بعد صفحة',
    labelEn: 'Page-by-page block',
    code: 'repeat page 1..2 {\n'
        '  repeat each all ayah pause reply 1s = 2\n'
        '} = 2 pause between 3s',
    descriptionAr: 'كل صفحة بنمطها مرتين ثم 3 ثوانٍ قبل الصفحة التالية.',
    descriptionEn: 'Each page with its pattern twice, then 3s before the next.',
  ),
];

/// The 4 overview pillars on Topic 0 (Introduction), ported from recitation.js lines 4481-4502.
const List<GuidePillar> kGuideOverviewPillars = [
  GuidePillar(
    iconSvg: '<path d="M12 2 4 6v6c0 4 3 7 8 10 5-3 8-6 8-10V6Z"/>',
    titleAr: 'تعمل داخل وردك فقط',
    titleEn: 'Works inside your Wird only',
    bodyAr:
        'كل قاعدة تكتبها أو تطلبها تبقى محصورة داخل حدود الورد المفتوح أمامك، فلا تتجاوزه ولا تغيّر ترتيب المصحف.',
    bodyEn:
        'Every rule stays within your open Wird bounds without expanding it or changing Mushaf order.',
  ),
  GuidePillar(
    iconSvg:
        '<path d="M17 2l4 4-4 4M3 11V9a4 4 0 0 1 4-4h14M7 22l-4-4 4-4M21 13v2a4 4 0 0 1-4 4H3"/>',
    titleAr: 'تكرار، وقفات، وسرعة مخصصة',
    titleEn: 'Custom repeats, pauses & speed',
    bodyAr:
        'كرّر آية أو صفحة أو سورة بالعدد الذي يناسبك، وأضف وقفات للترديد أو بين الآيات، وتحكّم بسرعة القارئ بدقة.',
    bodyEn:
        'Repeat any ayah, page, or surah, add pauses for reciting along or between ayahs, and tune speed precisely.',
  ),
  GuidePillar(
    iconSvg: '<path d="M9 12l2 2 4-4"/><circle cx="12" cy="12" r="9"/>',
    titleAr: 'المحلل يحميك قبل التشغيل',
    titleEn: 'Validated before playback',
    bodyAr:
        'يُفحص كل سطر قبل بدء الصوت؛ إن وُجد خطأ أو تعارض يخبرك به فورًا بوضوح فلا يعمل أي شيء خاطئ بصمت.',
    bodyEn:
        'Every line is checked before audio starts; errors or conflicts are reported clearly so nothing wrong plays silently.',
  ),
  GuidePillar(
    iconSvg:
        '<path d="M12 3l1.8 4.8L19 9.5l-4.2 3.2 1.4 5.3L12 15l-4.2 3 1.4-5.3L5 9.5l5.2-1.7Z"/>',
    titleAr: 'صف ما تريد بكلماتك مع «نبرة»',
    titleEn: 'Describe in your own words with Nabra',
    bodyAr:
        'لست مضطرًا لحفظ أي صيغة؛ اكتب ما تريد سماعه بلغتك العادية، وستتولى «نبرة» تجهيز الخطة وفحصها لك.',
    bodyEn:
        'No need to memorize syntax; describe what you want in plain words and Nabra prepares and validates the plan.',
  ),
];

/// Exact 8 guide topics from recitation.js lines 4166-4175 (`helpPages`).
const List<GuideTopic> kRecitationGuideTopics = [
  GuideTopic(
    id: 't0',
    iconSvg: '<path d="M12 3l2.2 5.2L20 9l-4.4 3.8L17 19l-5-3-5 3 1.4-6.2L4 9l5.8-.8z"/>',
    titleAr: 'مقدمة',
    titleEn: 'Introduction',
    introAr:
        'لغة التكرار طريقة قصيرة ودقيقة لتقول لمحراب كيف تريد أن تستمع: أي جزء من وردك، وكم مرة، وبأي وقفات وسرعة. كل سطر قاعدة واحدة، والمحلل يفحص الكود قبل التشغيل.',
    introEn:
        'The repeat language is a short, precise way to tell Mihrab how you want to listen: which part of your Wird, how many times, with which pauses and speed. Each line is one rule, validated before playback.',
    examples: [
      GuideExample(
        id: 'first',
        nameAr: 'أول سطر',
        nameEn: 'A first line',
        code: 'repeat page 1 = 3',
        noteAr: 'فعل، ثم هدف، ثم عدد: كرر الصفحة الأولى من وردك ثلاث مرات. هذا كل ما تحتاجه للبداية.',
        noteEn: 'A verb, a target, a count: repeat the first page of your Wird three times. That is all you need to start.',
      ),
      GuideExample(
        id: 'together',
        nameAr: 'جلسة كاملة',
        nameEn: 'A full session',
        code: 'start surah 1 ayah 1\n'
            'end surah 1 ayah 10\n'
            'set speed = 0.9\n'
            'repeat each all ayah pause reply 1s = 3\n'
            'repeat ayah 5 = 5',
        noteAr: 'أسطر قليلة تصنع جلسة حفظ: من الآية 1 إلى 10، كل آية ثلاث مرات مع ثانية بين القراءتين، والآية 5 خمس مرات، وسرعة أهدأ قليلًا.',
        noteEn: 'A few lines make a memorization session: ayahs 1 to 10, each three times with a second between readings, ayah 5 five times, and a slightly calmer speed.',
      ),
    ],
  ),
  GuideTopic(
    id: 't1',
    iconSvg: '<path d="m3 7 9-4 9 4-9 4zm0 5 9 4 9-4m-18 5 9 4 9-4"/>',
    titleAr: 'حدود التلاوة والترقيم',
    titleEn: 'Playback bounds and numbering',
    introAr: 'كل أمر يعمل داخل وردك فقط. start و end يضيّقان مجال التشغيل، وأي حاوية in تُقص تلقائيًا على هذا المجال.',
    introEn: 'Every command works inside your Wird only. start and end narrow playback, and any in container is automatically clipped to that range.',
    examples: [
      GuideExample(
        id: 'bounds',
        nameAr: 'البداية والنهاية',
        nameEn: 'Start and end',
        code: 'bounds surah 1 ayah 3 -> surah 1 ayah 10',
        noteAr: 'سطر واحد للبداية والنهاية بالوحدة نفسها على الطرفين. صيغة start/end القديمة ما زالت مقبولة.',
        noteEn: 'One line for start and end, with the same unit on both sides. The older start/end lines still work.',
      ),
      GuideExample(
        id: 'numbers',
        nameAr: 'الترقيم المطلق',
        nameEn: 'Absolute numbering',
        code: 'use global;\nrepeat surah 67 = 2',
        noteAr: 'دون use global; تُعد الوحدات داخل وردك: surah 1 أول سورة فيه. معها تصبح أرقام المصحف. رقم الآية دائمًا رقمها الحقيقي في سورتها.',
        noteEn: 'Without use global; units count inside your Wird: surah 1 is its first surah. With it, numbers are Mushaf numbers. An ayah number is always its real number in its surah.',
      ),
      GuideExample(
        id: 'bounded',
        nameAr: 'الحاوية داخل الحدود',
        nameEn: 'Container within bounds',
        code: 'start surah 1 ayah 5\nend surah 2 ayah 52\nrepeat all ayah in page 1..2 = 2',
        noteAr: 'الحاوية in تتقاطع دائمًا مع حدود التلاوة: هنا تبدأ الصفحتان من الآية 5 لأن start يبدأ منها. هذا تلقائي ولا يمكن تغييره.',
        noteEn: 'An in container always intersects the playback bounds: here both pages start at ayah 5 because start does. This is automatic and fixed.',
      ),
    ],
  ),
  GuideTopic(
    id: 't2',
    iconSvg: '<path d="M5 8h14M5 16h14M9 4 7 20m10-16-2 16"/>',
    titleAr: 'الوحدات والحاويات',
    titleEn: 'Units and containers',
    introAr: 'الصفحة والربع والحزب والجزء والسورة مجموعات من الآيات. نطاق الوحدات يُكرَّر وحدةً وحدة بالترتيب، والحاوية in تجعل الترقيم محليًا داخلها.',
    introEn: 'Page, rub, hizb, juz and surah are groups of ayahs. A range of units repeats one unit at a time, in order; an in container makes numbering local inside it.',
    examples: [
      GuideExample(
        id: 'units',
        nameAr: 'عدة وحدات',
        nameEn: 'Several units',
        code: 'repeat page 1..2 = 2',
        noteAr: 'تُعاد الصفحة 1 كاملة مرتين، ثم الصفحة 2 مرتين. النطاق لا يُدمج في مقطع واحد.',
        noteEn: 'Page 1 plays twice in full, then page 2 twice. The range is not merged into one passage.',
      ),
      GuideExample(
        id: 'local',
        nameAr: 'ترقيم محلي',
        nameEn: 'Local numbering',
        code: 'repeat page 2 in rub 1..2 = 2',
        noteAr: 'page 2 in rub 1..2 هي الصفحة الثانية داخل الربعين معًا، لا الصفحة 2 من الورد. نطاق الحاوية مكان واحد متصل.',
        noteEn: 'page 2 in rub 1..2 is the second page inside both rubs together, not page 2 of the Wird. A container range is one continuous place.',
      ),
      GuideExample(
        id: 'clip',
        nameAr: 'القص بـ clip',
        nameEn: 'Cutting with clip',
        code: 'repeat page 3 in surah 1 clip = 2',
        noteAr: 'الصفحة 3 تعبر حدود السورة، فيأخذ clip جزءها الواقع داخلها فقط.',
        noteEn: 'Page 3 crosses the surah boundary, so clip keeps only its part inside the surah.',
      ),
      GuideExample(
        id: 'noClip',
        nameAr: 'بلا clip',
        nameEn: 'Without clip',
        code: 'repeat page 3 in surah 1 = 2',
        noteAr: 'السطر نفسه دون clip مرفوض برسالة تذكر الجزء الواقع داخل الحاوية. المحلل لا يقص أي وحدة بصمت.',
        noteEn: 'The same line without clip is refused, and the message names the part inside the container. The parser never cuts a unit silently.',
      ),
    ],
  ),
  GuideTopic(
    id: 't3',
    iconSvg: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m7 9 3 3-3 3m6 0h4"/>',
    titleAr: 'المقطع وكل آية',
    titleEn: 'Passage or each ayah',
    introAr: 'نطاق الآيات بلا each مقطع واحد يُعاد كاملًا. مع each تُكرَّر كل آية وحدها قبل الانتقال إلى التالية.',
    introEn: 'An ayah range without each is one passage repeated in full. With each, every ayah repeats on its own before moving on.',
    examples: [
      GuideExample(
        id: 'block',
        nameAr: 'مقطع',
        nameEn: 'Passage',
        code: 'repeat ayah 3..10 in surah 1 = 2',
        noteAr: 'تُقرأ الآيات 3 إلى 10 متتابعة، ثم تُعاد كلها مرة ثانية.',
        noteEn: 'Ayahs 3 to 10 play in order, then the whole passage plays again.',
      ),
      GuideExample(
        id: 'each',
        nameAr: 'كل آية مع استثناء',
        nameEn: 'Each ayah, one exception',
        code: 'repeat each ayah 3..10 in surah 1 = 2\nrepeat ayah 7 in surah 1 = 4',
        noteAr: 'كل آية من 3 إلى 10 تُقرأ مرتين قبل التالية، والآية 7 أربع مرات لأن السطر المخصص لها أدق.',
        noteEn: 'Each ayah from 3 to 10 plays twice before the next; ayah 7 plays four times because its own line is more specific.',
      ),
      GuideExample(
        id: 'relative',
        nameAr: 'بالموضع لا بالرقم',
        nameEn: 'By position, not number',
        code: 'repeat each relative ayah 3..10 in surah 1 = 2',
        noteAr: 'relative تعدّ الآيات بترتيبها داخل المجال: الثالثة حتى العاشرة في السورة، أيًّا كانت أرقامها.',
        noteEn: 'relative counts ayahs by their order in the scope: the third to the tenth in the surah, whatever their numbers.',
      ),
      GuideExample(
        id: 'all',
        nameAr: 'كل آيات الورد',
        nameEn: 'Every ayah of the Wird',
        code: 'repeat each all ayah = 2',
        noteAr: 'each all ayah تكرر كل آية في الورد مرتين. و all ayah دون each تعيد الورد كله كمقطع واحد.',
        noteEn: 'each all ayah repeats every ayah of the Wird twice. all ayah without each repeats the whole Wird as one passage.',
      ),
      GuideExample(
        id: 'ambiguity',
        nameAr: 'رقم في أكثر من سورة',
        nameEn: 'Number in several surahs',
        code: 'repeat all ayah 28 in page 3..4 = 2',
        noteAr: 'الصفحتان 3–4 تضمان الآية 28 من سورتين. دون all يُرفض السطر حتى تحدد السورة بـ in surah. مع all تُكرَّر كلتاهما.',
        noteEn: 'Pages 3–4 contain ayah 28 of two surahs. Without all the line is refused until you name the surah with in surah; with all, both repeat.',
      ),
    ],
  ),
  GuideTopic(
    id: 't4',
    iconSvg: '<path d="m17 2 4 4-4 4M3 11V9a3 3 0 0 1 3-3h15M7 22l-4-4 4-4m14-1v2a3 3 0 0 1-3 3H3"/>',
    titleAr: 'الوقفات والسرعة',
    titleEn: 'Pauses and speed',
    introAr: 'reply وقفة بين تكرارات الشيء نفسه، و between وقفة عند الانتقال إلى التالي. تُكتب في سطر مستقل أو داخل سطر التكرار.',
    introEn: 'reply pauses between repetitions of the same thing; between pauses when moving to the next. Write them on their own line or inside the repeat line.',
    examples: [
      GuideExample(
        id: 'reply',
        nameAr: 'وقفة بين التكرارات',
        nameEn: 'Pause between repeats',
        code: 'repeat each ayah 3..10 in surah 1 = 2\npause reply each ayah 3..10 in surah 1 = 2s',
        noteAr: 'ثانيتان بين قراءتي الآية نفسها، ولا وقفة بعد آخر قراءة.',
        noteEn: 'Two seconds between the two readings of the same ayah; no pause after the last reading.',
      ),
      GuideExample(
        id: 'between',
        nameAr: 'وقفة عند الانتقال',
        nameEn: 'Pause when moving on',
        code: 'repeat each ayah 3..10 in surah 1 = 2\npause between each ayah 3..10 in surah 1 = 2s',
        noteAr: 'ثانيتان بعد آخر قراءة لكل آية، قبل الانتقال إلى الآية التالية.',
        noteEn: 'Two seconds after the last reading of each ayah, before moving to the next ayah.',
      ),
      GuideExample(
        id: 'inline',
        nameAr: 'داخل سطر التكرار',
        nameEn: 'Inside the repeat line',
        code: 'repeat each ayah 3..10 in surah 1 pause reply 2s speed 0.9 = 2',
        noteAr: 'بعد الهدف يمكن كتابة pause و speed و clip بأي ترتيب، كل منها كاملًا ومرة واحدة. الوقفة تعود على الهدف نفسه.',
        noteEn: 'After the target you can write pause, speed and clip in any order, each complete and once. The pause applies to the same target.',
      ),
      GuideExample(
        id: 'speed',
        nameAr: 'السرعة',
        nameEn: 'Speed',
        code: 'set speed = 1.2\nset ayah 7 in surah 1 speed = 1.1',
        noteAr: 'set speed للورد كله، و set مع هدف لسرعة خاصة به: الآية 7 بسرعة 1.1 وبقية الورد 1.2.',
        noteEn: 'set speed sets the whole Wird; set with a target sets its own speed: ayah 7 at 1.1, the rest at 1.2.',
      ),
    ],
  ),
  GuideTopic(
    id: 't5',
    iconSvg: '<path d="M12 4v16M6 20h12M5 8h14M5 8l-2.5 6a2.5 2.5 0 0 0 5 0zm14 0-2.5 6a2.5 2.5 0 0 0 5 0z"/>',
    titleAr: 'الأولوية',
    titleEn: 'Priority',
    introAr: 'إذا غطّت قاعدتان الآية نفسها فالأخص يتقدم: الآية المفردة أخص من each، والمقطع الأصغر أخص من الأكبر، والسطر المستقل يتقدم على ما كُتب داخل سطر التكرار.',
    introEn: 'When two rules cover the same ayah, the more specific wins: a single ayah beats each, a smaller passage beats a larger one, and a dedicated line beats what is written inside a repeat line.',
    examples: [
      GuideExample(
        id: 'smaller',
        nameAr: 'الأصغر يتقدم',
        nameEn: 'Smaller wins',
        code: 'repeat ayah 1..6 in surah 1 = 2\nrepeat ayah 3..4 in surah 1 = 3',
        noteAr: 'الآيات 3–4 تُعاد 3 مرات، وبقية المقطع 1–6 تُعاد مرتين على قطعتين: 1–2 ثم 5–6.',
        noteEn: 'Ayahs 3–4 repeat three times; the rest of passage 1–6 repeats twice in two pieces, 1–2 then 5–6.',
      ),
      GuideExample(
        id: 'lineWins',
        nameAr: 'السطر المستقل يتقدم',
        nameEn: 'Dedicated line wins',
        code: 'repeat ayah 1..3 in surah 1 pause reply 2s = 2\npause reply ayah 1..3 in surah 1 = 5s',
        noteAr: 'الوقفة المستقلة 5 ثوانٍ تلغي وقفة الثانيتين المكتوبة داخل سطر التكرار. والأمر نفسه للسرعة.',
        noteEn: 'The dedicated 5-second pause overrides the 2-second pause written inside the repeat line. The same holds for speed.',
      ),
      GuideExample(
        id: 'multiply',
        nameAr: 'التكرار يتضاعف',
        nameEn: 'Repeats multiply',
        code: 'repeat ayah 1..4 in surah 1 = 2\nrepeat ayah 2 in surah 1 = 3',
        noteAr: 'تكرار الآية يُضرب في تكرار مقطعها: الآية 2 تُقرأ 3 مرات في كل مرور على المقطع 1–4، أي 6 مرات.',
        noteEn: 'An ayah’s repeat multiplies with its passage’s repeat: ayah 2 plays three times on each pass of 1–4, six times in all.',
      ),
      GuideExample(
        id: 'surahWins',
        nameAr: 'السورة أولًا',
        nameEn: 'Surah first',
        code: 'repeat surah 1 = 2\nrepeat page 1 = 3',
        noteAr: 'السورة تتقدم على أي صفحة أو ربع أو حزب أو جزء يتقاطع معها، مهما كان حجمها، ويظهر تنبيه بذلك.',
        noteEn: 'A surah beats any page, rub, hizb or juz it overlaps, whatever its size, and a warning says so.',
      ),
    ],
  ),
  GuideTopic(
    id: 't7',
    iconSvg: '<path d="M4 4h16v16H4zM8 9h8m-8 5h5"/>',
    titleAr: 'البلوكات',
    titleEn: 'Blocks',
    introAr: 'البلوك يطبّق الأسطر بين { و } داخل هدف محدد. نطاق الصفحات أو السور ينشئ نسخة لكل وحدة، أما نطاق الآيات فيبقى مقطعًا واحدًا.',
    introEn: 'A block applies the lines between { and } within a target. A page or surah range creates one instance per unit; an ayah range stays one contiguous segment.',
    examples: [
      GuideExample(
        id: 'blockPages',
        nameAr: 'صفحة بعد صفحة',
        nameEn: 'Page after page',
        code: 'repeat page 1..2 {\nrepeat each all ayah pause reply 1s = 2\n} = 2 pause between 3s',
        noteAr: 'الصفحة 1 بنمطها مرتين، ثم الصفحة 2 بالنمط نفسه مرتين: كل آية مرتين مع ثانية بين قراءتيها، و3 ثوانٍ قبل الصفحة التالية.',
        noteEn: 'Page 1 with its pattern twice, then page 2 the same way: each ayah twice with a second between readings, and 3 s before the next page.',
      ),
      GuideExample(
        id: 'blockEach',
        nameAr: 'آية آية',
        nameEn: 'Ayah by ayah',
        code: 'repeat ayah 1..3 in surah 1 {\nrepeat each all ayah = 3\npause between each all ayah = 2s\n}',
        noteAr: 'الآيات 1–3 مقطع واحد في رأس البلوك. داخله، تكرّر قاعدة each كل آية ثلاث مرات، وتضيف قاعدة pause between each وقفة ثانيتين قبل الآية التالية.',
        noteEn: 'Ayahs 1–3 form one segment in the block header. Inside, the each rule repeats each ayah three times, and pause between each adds two seconds before the next ayah.',
      ),
      GuideExample(
        id: 'blockOutside',
        nameAr: 'سطر خارج البلوك',
        nameEn: 'A line outside',
        code: 'repeat page 1 {\nrepeat all ayah = 2\n}\nrepeat page 2 = 5',
        noteAr: 'عند وجود بلوكات يُتجاهل كل سطر خارجها، ويظهر تنبيه يطلب كتابته داخل البلوك الذي ينتمي إليه.',
        noteEn: 'With blocks present, every line outside them is ignored and a warning asks you to write it inside the block it belongs to.',
      ),
    ],
  ),
  GuideTopic(
    id: 't6',
    iconSvg: '<path d="M8 4C5 4 6 10 3 12c3 2 2 8 5 8m8-16c3 0 2 6 5 8-3 2-2 8-5 8"/>',
    titleAr: 'التكرار التلقائي',
    titleEn: 'Automatic repeat',
    introAr: 'اكتب سقف التكرار صراحة من 1 إلى 10. يتحدد عدد تكرار كل آية بحسب طولها مقارنة بأطول آية داخل حدود التشغيل.',
    introEn: 'Set an explicit cap from 1 to 10. Each ayah’s repeat count follows its length relative to the longest ayah within playback bounds.',
    examples: [
      GuideExample(
        id: 'auto',
        nameAr: 'تكرار بحسب طول الآية',
        nameEn: 'Repeats by ayah length',
        code: 'automatic repeat ayah 4',
        noteAr: 'السقف 4 في هذا السطر نفسه: تتكرر أطول آية أربع مرات، والأقصر أقل بحسب طولها، وبحد أدنى مرة واحدة.',
        noteEn: 'This line itself sets a cap of 4: the longest ayah repeats four times, shorter ayahs fewer times according to length, with a minimum of once.',
      ),
      GuideExample(
        id: 'fixed',
        nameAr: 'تكرار each يبقى ثابتًا',
        nameEn: 'each remains fixed',
        code: 'automatic repeat ayah 5 times\nrepeat each ayah 1..3 in surah 1 = 2',
        noteAr: 'الآيات 1–3 من السورة الأولى تتكرر مرتين بالضبط بسبب قاعدة each الصريحة؛ بقية الآيات تتكرر بحسب طولها حتى السقف 5.',
        noteEn: 'Ayahs 1–3 of the first surah repeat exactly twice because of the explicit each rule. Other ayahs follow their length up to the cap of 5.',
      ),
      GuideExample(
        id: 'autoBlock',
        nameAr: 'سقف الآية وتكرار الصفحة مستقلان',
        nameEn: 'Ayah cap and page repeats are independent',
        code: 'automatic repeat ayah 4 times\nrepeat page 1 = 2',
        noteAr: 'السقف الآلي لكل آية هو 4. تُعاد الصفحة الأولى كاملة مرتين، وفي كل دورة تتكرر آياتها بحسب طولها حتى 4.',
        noteEn: 'The automatic cap for each ayah is 4. Page 1 plays twice as a whole; within each pass, its ayahs repeat by length up to 4.',
      ),
    ],
  ),
];
