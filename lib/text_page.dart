import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'core.dart';

class TextPage extends StatefulWidget {
  const TextPage({super.key});

  @override
  State<TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<TextPage> {
  final _ctl = TextEditingController();
  final _speech = stt.SpeechToText();
  Timer? _timer;
  String _result = '';
  String? _detected, _err, _effSrc;
  bool _busy = false,
      _listening = false,
      _speechReady = false,
      _autoSpeak = false,
      _needDl = false;
  int _seq = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _ctl.dispose();
    _speech.cancel();
    Voice.stop();
    super.dispose();
  }

  void _schedule({bool now = false}) {
    _timer?.cancel();
    if (_ctl.text.trim().isEmpty) {
      _seq++;
      setState(() {
        _result = '';
        _detected = null;
        _err = null;
        _needDl = false;
        _busy = false;
      });
      return;
    }
    _timer = Timer(Duration(milliseconds: now ? 0 : 800), _translate);
  }

  Future<void> _translate() async {
    final text = _ctl.text.trim();
    if (text.isEmpty) return;
    final seq = ++_seq;
    var src = app.src;
    String? det;
    if (src == 'auto') {
      det = await Tr.detect(text);
      if (!mounted || seq != _seq) return;
      if (det == null) {
        setState(() {
          _result = '';
          _detected = null;
          _needDl = false;
          _busy = false;
          _err = 'تعذّر كشف اللغة، اختر لغة المصدر يدويًا';
        });
        return;
      }
      src = det;
    }
    final tgt = app.tgt;
    _effSrc = src;
    final miss = await Tr.missingModels(src, tgt);
    if (!mounted || seq != _seq) return;
    if (miss.isNotEmpty) {
      setState(() {
        _detected = det;
        _result = '';
        _busy = false;
        _needDl = true;
        _err = 'حزم اللغات غير محمّلة: ${miss.map(langName).join('، ')}';
      });
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
      _needDl = false;
      _detected = det;
    });
    try {
      final out = await Tr.translate(text, src, tgt);
      if (!mounted || seq != _seq) return;
      setState(() {
        _result = out;
        _busy = false;
      });
      app.addHistory(Entry(text: text, result: out, src: src, tgt: tgt));
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _busy = false;
        _err = 'حدث خطأ أثناء الترجمة، حاول مجددًا';
      });
    }
  }

  void _swap() {
    final s = app.src == 'auto' ? (_detected ?? 'en') : app.src;
    final newSrc = app.tgt;
    if (_result.isNotEmpty) _ctl.text = _result;
    app.setLangs(newSrc, s);
    _schedule(now: true);
  }

  Future<void> _speak(String t, String? code) async {
    if (code == null) {
      toast(context, 'اختر لغة المصدر أولًا');
      return;
    }
    final ok = await Voice.speak(t, code);
    if (!ok && mounted) {
      toast(context,
          'صوت ${langName(code)} غير متوفر على جهازك. ثبّت حزمة الصوت من إعدادات تحويل النص إلى كلام');
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text;
    if (t != null && t.isNotEmpty) {
      _ctl.text = t;
      setState(() {});
      _schedule(now: true);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final src = app.src;
    if (src == 'auto') {
      toast(context, 'اختر لغة المصدر لاستخدام الميكروفون');
      return;
    }
    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted) {
            setState(() => _listening = false);
          }
        },
        onError: (e) {
          if (mounted) {
            setState(() => _listening = false);
            toast(context, 'تعذّر التعرف على الصوت، تحقق من إذن الميكروفون');
          }
        },
      );
      if (!_speechReady) {
        if (mounted) toast(context, 'التعرف على الصوت غير متاح أو إذن الميكروفون مرفوض');
        return;
      }
    }
    const alias = {'he': 'iw', 'id': 'in'};
    String? lid;
    for (final l in await _speech.locales()) {
      final id = l.localeId.replaceAll('-', '_');
      final a = alias[src];
      if (id == src || id.startsWith('${src}_') || (a != null && (id == a || id.startsWith('${a}_')))) {
        lid = l.localeId;
        break;
      }
    }
    if (lid == null) {
      if (mounted) toast(context, 'لغة المصدر غير مدعومة في التعرف على الصوت على جهازك');
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      localeId: lid,
      partialResults: true,
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 4),
      listenMode: stt.ListenMode.dictation,
      onResult: (r) {
        if (!mounted) return;
        _ctl.text = r.recognizedWords;
        _ctl.selection = TextSelection.collapsed(offset: _ctl.text.length);
        setState(() {});
        if (r.finalResult) {
          _timer?.cancel();
          _translate().then((_) {
            if (_autoSpeak && mounted && _result.isNotEmpty) _speak(_result, app.tgt);
          });
        } else {
          _schedule();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final entry = _result.isEmpty
            ? null
            : Entry(
                text: _ctl.text.trim(),
                result: _result,
                src: _effSrc ?? app.src,
                tgt: app.tgt);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            LangBar(
              src: app.src,
              tgt: app.tgt,
              auto: true,
              detected: _detected,
              onSwap: _swap,
              onSrc: (c) {
                app.setLangs(c, app.tgt);
                _schedule(now: true);
              },
              onTgt: (c) {
                app.setLangs(app.src, c);
                _schedule(now: true);
              },
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Column(
                  children: [
                    TextField(
                      controller: _ctl,
                      minLines: 4,
                      maxLines: 8,
                      textDirection: dirOf(_ctl.text),
                      style: const TextStyle(fontSize: 20),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'اكتب أو الصق النص هنا...',
                      ),
                      onChanged: (_) {
                        setState(() {});
                        _schedule();
                      },
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'ترجمة بالميكروفون',
                          icon: Icon(_listening ? Icons.mic : Icons.mic_none,
                              color: _listening ? Colors.red : null),
                          onPressed: _toggleMic,
                        ),
                        IconButton(
                          tooltip: 'نطق النص الأصلي',
                          icon: const Icon(Icons.volume_up_outlined),
                          onPressed: _ctl.text.trim().isEmpty
                              ? null
                              : () => _speak(_ctl.text.trim(),
                                  _effSrc ?? (app.src == 'auto' ? null : app.src)),
                        ),
                        IconButton(
                          tooltip: 'لصق',
                          icon: const Icon(Icons.content_paste),
                          onPressed: _paste,
                        ),
                        const Spacer(),
                        if (_ctl.text.isNotEmpty)
                          IconButton(
                            tooltip: 'مسح',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _ctl.clear();
                              _schedule(now: true);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            if (_err != null)
              Card(
                color: cs.errorContainer,
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(_err!),
                  trailing: _needDl
                      ? FilledButton(
                          onPressed: () async {
                            final s = _effSrc;
                            if (s == null) return;
                            final ok = await ensureModels(context, s, app.tgt);
                            if (ok) _translate();
                          },
                          child: const Text('تحميل'),
                        )
                      : null,
                ),
              ),
            if (_result.isNotEmpty)
              Card(
                color: cs.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: SelectableText(
                          _result,
                          textDirection: dirOf(_result),
                          style: const TextStyle(fontSize: 22, height: 1.4),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'نسخ الترجمة',
                            icon: const Icon(Icons.copy),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: _result));
                              if (context.mounted) toast(context, 'تم نسخ الترجمة');
                            },
                          ),
                          IconButton(
                            tooltip: 'مشاركة',
                            icon: const Icon(Icons.share),
                            onPressed: () => Share.share(_result),
                          ),
                          IconButton(
                            tooltip: 'نطق الترجمة',
                            icon: const Icon(Icons.volume_up),
                            onPressed: () => _speak(_result, app.tgt),
                          ),
                          IconButton(
                            tooltip: 'المفضلة',
                            icon: Icon(entry != null && app.isFav(entry)
                                ? Icons.star
                                : Icons.star_border),
                            onPressed: entry == null ? null : () => app.toggleFav(entry),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('نطق الترجمة تلقائيًا بعد الميكروفون'),
              value: _autoSpeak,
              onChanged: (v) => setState(() => _autoSpeak = v),
            ),
            Text(
              'التعرف على الصوت دون إنترنت يتطلب تثبيت حزمة اللغة الصوتية من إعدادات Google على جهازك.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}
