import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ======================= اللغات =======================
const Map<String, String> kNames = {
  'ar': 'العربية', 'en': 'الإنجليزية', 'fr': 'الفرنسية', 'es': 'الإسبانية',
  'de': 'الألمانية', 'it': 'الإيطالية', 'pt': 'البرتغالية', 'ru': 'الروسية',
  'tr': 'التركية', 'zh': 'الصينية', 'ja': 'اليابانية', 'ko': 'الكورية',
  'hi': 'الهندية', 'af': 'الأفريكانية', 'sq': 'الألبانية', 'be': 'البيلاروسية',
  'bn': 'البنغالية', 'bg': 'البلغارية', 'ca': 'الكتالانية', 'hr': 'الكرواتية',
  'cs': 'التشيكية', 'da': 'الدنماركية', 'nl': 'الهولندية', 'eo': 'الإسبرانتو',
  'et': 'الإستونية', 'fi': 'الفنلندية', 'gl': 'الغاليكية', 'ka': 'الجورجية',
  'el': 'اليونانية', 'gu': 'الغوجاراتية', 'ht': 'الكريولية الهايتية',
  'he': 'العبرية', 'hu': 'المجرية', 'is': 'الأيسلندية', 'id': 'الإندونيسية',
  'ga': 'الأيرلندية', 'kn': 'الكانادا', 'lt': 'الليتوانية', 'lv': 'اللاتفية',
  'mk': 'المقدونية', 'mr': 'الماراثية', 'ms': 'الملايو', 'mt': 'المالطية',
  'no': 'النرويجية', 'fa': 'الفارسية', 'pl': 'البولندية', 'ro': 'الرومانية',
  'sk': 'السلوفاكية', 'sl': 'السلوفينية', 'sw': 'السواحيلية', 'sv': 'السويدية',
  'tl': 'التاغالوغية', 'ta': 'التاميلية', 'te': 'التيلوغوية', 'th': 'التايلاندية',
  'uk': 'الأوكرانية', 'ur': 'الأردية', 'vi': 'الفيتنامية', 'cy': 'الويلزية',
};

const List<String> _popular = [
  'ar', 'en', 'fr', 'es', 'de', 'it', 'pt', 'ru', 'tr', 'zh', 'ja', 'ko', 'hi'
];

final List<String> kCodes = () {
  final avail = TranslateLanguage.values.map((l) => l.bcpCode).toSet();
  return <String>[
    ..._popular.where(avail.contains),
    ...kNames.keys.where((c) => !_popular.contains(c) && avail.contains(c)),
  ];
}();

const Map<String, String> _alias = {
  'iw': 'he', 'fil': 'tl', 'nb': 'no', 'nn': 'no', 'in': 'id',
};

String langName(String c) => c == 'auto' ? 'كشف تلقائي' : (kNames[c] ?? c);

TextDirection dirOf(String s) =>
    RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]').hasMatch(s)
        ? TextDirection.rtl
        : TextDirection.ltr;

// ======================= الحالة =======================
class Entry {
  final String text, result, src, tgt;
  final int time;
  Entry({
    required this.text,
    required this.result,
    required this.src,
    required this.tgt,
    int? time,
  }) : time = time ?? DateTime.now().millisecondsSinceEpoch;

  String get key => '$src|$tgt|$text';

  Map<String, dynamic> toJson() =>
      {'t': text, 'r': result, 's': src, 'g': tgt, 'd': time};

  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
        text: j['t'] as String,
        result: j['r'] as String,
        src: j['s'] as String,
        tgt: j['g'] as String,
        time: j['d'] as int,
      );
}

class AppState extends ChangeNotifier {
  SharedPreferences? _p;
  ThemeMode themeMode = ThemeMode.system;
  String src = 'auto';
  String tgt = 'en';
  List<Entry> history = [];
  List<Entry> favorites = [];

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _p = p;
      themeMode = ThemeMode.values[(p.getInt('theme') ?? 0).clamp(0, 2)];
      src = p.getString('src') ?? 'auto';
      tgt = p.getString('tgt') ?? 'en';
      history = _read('history');
      favorites = _read('favs');
    } catch (_) {}
  }

  List<Entry> _read(String k) {
    try {
      final raw = _p?.getString(k);
      if (raw == null) return [];
      return (jsonDecode(raw) as List)
          .map((e) => Entry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  void _save() {
    _p?.setString('history', jsonEncode(history.map((e) => e.toJson()).toList()));
    _p?.setString('favs', jsonEncode(favorites.map((e) => e.toJson()).toList()));
  }

  void setTheme(ThemeMode m) {
    themeMode = m;
    _p?.setInt('theme', m.index);
    notifyListeners();
  }

  void setLangs(String s, String t) {
    src = s;
    tgt = t;
    _p?.setString('src', s);
    _p?.setString('tgt', t);
    notifyListeners();
  }

  void addHistory(Entry e) {
    if (history.isNotEmpty) {
      final f = history.first;
      if (f.src == e.src &&
          f.tgt == e.tgt &&
          (e.time - f.time) < 60000 &&
          (e.text.startsWith(f.text) || f.text.startsWith(e.text))) {
        history.removeAt(0);
      }
    }
    history.removeWhere((x) => x.key == e.key);
    history.insert(0, e);
    if (history.length > 300) history = history.sublist(0, 300);
    _save();
    notifyListeners();
  }

  void removeHistory(Entry e) {
    history.removeWhere((x) => x.key == e.key);
    _save();
    notifyListeners();
  }

  void clearHistory() {
    history = [];
    _save();
    notifyListeners();
  }

  bool isFav(Entry e) => favorites.any((x) => x.key == e.key);

  void toggleFav(Entry e) {
    if (isFav(e)) {
      favorites.removeWhere((x) => x.key == e.key);
    } else {
      favorites.insert(0, e);
    }
    _save();
    notifyListeners();
  }
}

final AppState app = AppState();
final ValueNotifier<int> modelsRev = ValueNotifier<int>(0);

// ======================= الترجمة (ML Kit) =======================
class Tr {
  static final OnDeviceTranslatorModelManager mgr = OnDeviceTranslatorModelManager();
  static final Map<String, OnDeviceTranslator> _ts = {};
  static LanguageIdentifier? _lid;

  static TranslateLanguage _l(String c) =>
      TranslateLanguage.values.firstWhere((l) => l.bcpCode == c);

  static OnDeviceTranslator _get(String s, String t) {
    final k = '$s>$t';
    final ex = _ts.remove(k);
    if (ex != null) {
      _ts[k] = ex;
      return ex;
    }
    if (_ts.length >= 4) {
      final first = _ts.keys.first;
      _ts.remove(first)?.close();
    }
    return _ts[k] =
        OnDeviceTranslator(sourceLanguage: _l(s), targetLanguage: _l(t));
  }

  static Future<String?> detect(String text) async {
    try {
      _lid ??= LanguageIdentifier(confidenceThreshold: 0.4);
      final raw = await _lid!.identifyLanguage(text);
      if (raw == 'und') return null;
      var c = raw.split('-').first;
      c = _alias[c] ?? c;
      return kCodes.contains(c) ? c : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> translate(String text, String src, String tgt) async {
    if (text.trim().isEmpty) return '';
    if (src == tgt) return text;
    return _get(src, tgt).translateText(text);
  }

  static Future<List<String>> missingModels(String src, String tgt) async {
    final need = <String>{src, tgt, if (src != 'en' && tgt != 'en') 'en'};
    final out = <String>[];
    for (final c in need) {
      try {
        if (!await mgr.isModelDownloaded(c)) out.add(c);
      } catch (_) {
        out.add(c);
      }
    }
    return out;
  }

  static Future<bool> download(String c) async {
    try {
      final ok = await mgr.downloadModel(c, isWifiRequired: false);
      modelsRev.value++;
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> delete(String c) async {
    try {
      final ok = await mgr.deleteModel(c);
      modelsRev.value++;
      return ok;
    } catch (_) {
      return false;
    }
  }
}

// ======================= النطق (TTS) =======================
const Map<String, String> _ttsLocale = {
  'en': 'en-US', 'pt': 'pt-BR', 'zh': 'zh-CN', 'ja': 'ja-JP', 'ko': 'ko-KR',
  'hi': 'hi-IN', 'he': 'he-IL', 'id': 'id-ID', 'no': 'nb-NO', 'tl': 'fil-PH',
};

class Voice {
  static final FlutterTts _tts = FlutterTts();

  static Future<bool> speak(String text, String code) async {
    try {
      final loc = _ttsLocale[code] ?? code;
      final ok = await _tts.isLanguageAvailable(loc);
      if (ok != true && ok != 1) return false;
      await _tts.setLanguage(loc);
      await _tts.setSpeechRate(0.45);
      await _tts.stop();
      await _tts.speak(text);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}

// ======================= واجهة مشتركة =======================
void toast(BuildContext c, String m) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
}

Future<String?> pickLang(BuildContext context,
    {required String current, bool auto = false, List<String>? only}) {
  final codes = only ?? kCodes;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      builder: (c, sc) => ListView(
        controller: sc,
        children: [
          if (auto)
            ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('كشف تلقائي'),
              trailing: current == 'auto' ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, 'auto'),
            ),
          for (final k in codes)
            ListTile(
              title: Text(langName(k)),
              subtitle: Text(k),
              trailing: current == k ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, k),
            ),
        ],
      ),
    ),
  );
}

class LangBar extends StatelessWidget {
  const LangBar({
    super.key,
    required this.src,
    required this.tgt,
    required this.onSrc,
    required this.onTgt,
    this.onSwap,
    this.auto = false,
    this.srcOnly,
    this.detected,
  });

  final String src, tgt;
  final String? detected;
  final bool auto;
  final List<String>? srcOnly;
  final ValueChanged<String> onSrc, onTgt;
  final VoidCallback? onSwap;

  @override
  Widget build(BuildContext context) {
    final srcLabel = src == 'auto'
        ? (detected != null ? 'تلقائي: ${langName(detected!)}' : 'كشف تلقائي')
        : langName(src);
    return Row(
      children: [
        Expanded(
          child: FilledButton.tonal(
            onPressed: () async {
              final r = await pickLang(context,
                  current: src, auto: auto, only: srcOnly);
              if (r != null) onSrc(r);
            },
            child: Text(srcLabel, overflow: TextOverflow.ellipsis),
          ),
        ),
        IconButton(
          tooltip: 'تبديل اللغات',
          onPressed: onSwap,
          icon: const Icon(Icons.swap_horiz),
        ),
        Expanded(
          child: FilledButton.tonal(
            onPressed: () async {
              final r = await pickLang(context, current: tgt);
              if (r != null) onTgt(r);
            },
            child: Text(langName(tgt), overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
    );
  }
}

/// يتأكد من وجود حزم اللغات، ويعرض تحميلها إن كانت ناقصة.
Future<bool> ensureModels(BuildContext context, String src, String tgt) async {
  final miss = await Tr.missingModels(src, tgt);
  if (miss.isEmpty) return true;
  if (!context.mounted) return false;
  final names = miss.map(langName).join('، ');
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('حزم لغات ناقصة'),
      content: Text(
          'لتعمل الترجمة بدون إنترنت يجب تحميل: $names (حوالي 30 ميغابايت لكل لغة). تحتاج إلى اتصال بالإنترنت مرة واحدة فقط.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تحميل')),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('جارٍ تحميل حزم اللغات...')),
        ]),
      ),
    ),
  );
  var all = true;
  for (final c in miss) {
    if (!await Tr.download(c)) {
      all = false;
      break;
    }
  }
  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
    if (!all) toast(context, 'فشل التحميل، تأكد من اتصالك بالإنترنت وحاول مجددًا');
  }
  return all;
}
