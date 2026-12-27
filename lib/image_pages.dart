import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'core.dart';

// ======================= OCR =======================
const Set<String> _latin = {
  'af', 'sq', 'ca', 'hr', 'cs', 'da', 'nl', 'en', 'eo', 'et', 'fi', 'fr', 'gl',
  'de', 'ht', 'hu', 'is', 'id', 'ga', 'it', 'lv', 'lt', 'ms', 'mt', 'no', 'pl',
  'pt', 'ro', 'sk', 'sl', 'es', 'sw', 'sv', 'tl', 'tr', 'vi', 'cy'
};

final TextRecognitionScript _deva =
    TextRecognitionScript.values.firstWhere((s) => s.name.startsWith('devan'));

TextRecognitionScript? scriptFor(String c) {
  if (_latin.contains(c)) return TextRecognitionScript.latin;
  switch (c) {
    case 'zh':
      return TextRecognitionScript.chinese;
    case 'ja':
      return TextRecognitionScript.japanese;
    case 'ko':
      return TextRecognitionScript.korean;
    case 'hi':
    case 'mr':
      return _deva;
  }
  return null;
}

List<String> get ocrSources => kCodes.where((c) => scriptFor(c) != null).toList();

class OcrBlock {
  OcrBlock(this.rect, this.text, this.lines);
  final Rect rect;
  final String text;
  final int lines;
  String? tr;
}

class OverlayLayer extends StatelessWidget {
  const OverlayLayer({super.key, required this.blocks});
  final List<OcrBlock> blocks;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (final b in blocks)
          if (b.tr != null && b.tr!.isNotEmpty)
            Positioned(
              left: b.rect.left,
              top: b.rect.top,
              width: b.rect.width,
              height: b.rect.height,
              child: Container(
                color: const Color(0xE6101418),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: b.rect.width),
                    child: Text(
                      b.tr!,
                      textDirection: dirOf(b.tr!),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        height: 1.1,
                        fontSize: (b.rect.height / (b.lines < 1 ? 1 : b.lines) * 0.75)
                            .clamp(10.0, 80.0),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

// ======================= الواجهة الرئيسية للتصوير =======================
class ImageHub extends StatelessWidget {
  const ImageHub({super.key});

  Widget _card(BuildContext c, IconData i, String t, String s, Widget page) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => page)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(i, size: 44),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t, style: Theme.of(c).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(s),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _card(context, Icons.camera_alt_outlined, 'ترجمة مباشرة بالكاميرا',
            'وجّه الكاميرا إلى أي نص وستظهر الترجمة فوقه مباشرة', const LiveCameraPage()),
        const SizedBox(height: 8),
        _card(context, Icons.photo_library_outlined, 'ترجمة صورة من المعرض',
            'استخراج النص من الصورة (OCR) وترجمته ونسخه', const GalleryPage()),
        const SizedBox(height: 16),
        Text(
          'قراءة النص من الصور تدعم الحروف اللاتينية والصينية واليابانية والكورية والهندية. العربية والروسية غير مدعومتين كلغة مصدر في الصور، لكن يمكن الترجمة إليهما.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ======================= الكاميرا المباشرة =======================
class LiveCameraPage extends StatefulWidget {
  const LiveCameraPage({super.key});

  @override
  State<LiveCameraPage> createState() => _LiveCameraPageState();
}

class _LiveCameraPageState extends State<LiveCameraPage> with WidgetsBindingObserver {
  CameraController? _cam;
  late String _src;
  late String _tgt;
  late TextRecognizer _rec;
  List<OcrBlock> _blocks = [];
  Size? _upright;
  final Map<String, String> _cache = {};
  bool _busy = false, _frozen = false, _torch = false, _ready = false;
  bool _initing = false;
  String? _error;
  int _last = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _src = scriptFor(app.src) != null ? app.src : 'en';
    _tgt = app.tgt == _src ? 'ar' : app.tgt;
    _rec = TextRecognizer(script: scriptFor(_src)!);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _cam;
    _cam = null;
    if (c != null) _stop(c);
    _rec.close();
    super.dispose();
  }

  Future<void> _stop(CameraController c) async {
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    try {
      await c.dispose();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) {
      final c = _cam;
      if (c != null) {
        _cam = null;
        _stop(c);
        if (mounted) setState(() {});
      }
    } else if (s == AppLifecycleState.resumed && _cam == null && !_initing && mounted) {
      _init();
    }
  }

  Future<void> _init() async {
    if (_initing) return;
    _initing = true;
    if (mounted) setState(() => _error = null);
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'no camera');
      final d = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctl = CameraController(
        d,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await ctl.initialize();
      await ctl.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (!mounted) {
        await ctl.dispose();
        return;
      }
      _cam = ctl;
      _torch = false;
      await _checkModels();
      await ctl.startImageStream(_onFrame);
      if (mounted) setState(() {});
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code.toLowerCase().contains('denied')
            ? 'يجب السماح للتطبيق باستخدام الكاميرا من إعدادات الجهاز'
            : 'تعذّر تشغيل الكاميرا');
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تشغيل الكاميرا');
    } finally {
      _initing = false;
    }
  }

  Future<void> _checkModels() async {
    final m = await Tr.missingModels(_src, _tgt);
    if (mounted) setState(() => _ready = m.isEmpty);
  }

  void _onFrame(CameraImage img) {
    if (_busy || _frozen || !_ready) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _last < 600) return;
    _last = now;
    _busy = true;
    _process(img).whenComplete(() => _busy = false);
  }

  Future<void> _process(CameraImage img) async {
    try {
      final c = _cam;
      if (c == null || img.planes.length != 1) return;
      final rot = InputImageRotationValue.fromRawValue(c.description.sensorOrientation);
      if (rot == null) return;
      final plane = img.planes.first;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(img.width.toDouble(), img.height.toDouble()),
          rotation: rot,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final src = _src, tgt = _tgt;
      final res = await _rec.processImage(input);
      final swap = rot == InputImageRotation.rotation90deg ||
          rot == InputImageRotation.rotation270deg;
      final upright = swap
          ? Size(img.height.toDouble(), img.width.toDouble())
          : Size(img.width.toDouble(), img.height.toDouble());
      final blocks = <OcrBlock>[];
      for (final b in res.blocks) {
        final txt = b.text.replaceAll('\n', ' ').trim();
        if (txt.length < 2) continue;
        final ck = '$src>$tgt|$txt';
        var tr = _cache[ck];
        if (tr == null) {
          tr = await Tr.translate(txt, src, tgt);
          if (_cache.length > 300) _cache.clear();
          _cache[ck] = tr;
        }
        blocks.add(OcrBlock(b.boundingBox, txt, b.lines.length)..tr = tr);
      }
      if (!mounted || src != _src || tgt != _tgt) return;
      setState(() {
        _blocks = blocks;
        _upright = upright;
      });
    } catch (_) {}
  }

  Future<void> _setLangs(String s, String t) async {
    if (s != _src) {
      final old = _rec;
      _rec = TextRecognizer(script: scriptFor(s)!);
      old.close();
    }
    setState(() {
      _src = s;
      _tgt = t;
      _blocks = [];
      _cache.clear();
    });
    await _checkModels();
  }

  Future<void> _toggleTorch() async {
    final c = _cam;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {
      if (mounted) toast(context, 'الفلاش غير متاح');
    }
  }

  Future<void> _copy(String t, String msg) async {
    if (t.isEmpty) {
      toast(context, 'لا يوجد نص بعد');
      return;
    }
    await Clipboard.setData(ClipboardData(text: t));
    if (mounted) toast(context, msg);
  }

  Widget _preview(CameraController c) {
    final ps = c.value.previewSize ?? const Size(1280, 720);
    final s = _upright ?? Size(ps.height, ps.width);
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: s.width,
            height: s.height,
            child: Stack(
              children: [
                Positioned.fill(child: CameraPreview(c)),
                Positioned.fill(child: IgnorePointer(child: OverlayLayer(blocks: _blocks))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _cam;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (c != null && c.value.isInitialized)
            _preview(c)
          else
            Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white, fontSize: 16)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _init, child: const Text('إعادة المحاولة')),
                        ],
                      ),
                    )
                  : const CircularProgressIndicator(),
            ),
          SafeArea(
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.all(8),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const BackButton(color: Colors.white),
                      Expanded(
                        child: LangBar(
                          src: _src,
                          tgt: _tgt,
                          srcOnly: ocrSources,
                          onSrc: (s) => _setLangs(s, _tgt == s ? _src : _tgt),
                          onTgt: (t) => _setLangs(_src, t),
                          onSwap: scriptFor(_tgt) != null ? () => _setLangs(_tgt, _src) : null,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (!_ready && c != null)
                  Container(
                    margin: const EdgeInsets.all(12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'حمّل حزم اللغات المطلوبة ليعمل التعرف والترجمة بدون إنترنت',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final ok = await ensureModels(context, _src, _tgt);
                            if (ok) await _checkModels();
                          },
                          child: const Text('تحميل'),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'الفلاش',
                        onPressed: _toggleTorch,
                        icon: Icon(_torch ? Icons.flash_on : Icons.flash_off),
                      ),
                      IconButton.filledTonal(
                        tooltip: _frozen ? 'استئناف' : 'تجميد',
                        onPressed: () => setState(() => _frozen = !_frozen),
                        icon: Icon(_frozen ? Icons.play_arrow : Icons.pause),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'نسخ النص الأصلي',
                        onPressed: () => _copy(
                            _blocks.map((b) => b.text).join('\n'), 'تم نسخ النص الأصلي'),
                        icon: const Icon(Icons.text_fields),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'نسخ الترجمة',
                        onPressed: () => _copy(
                            _blocks.map((b) => b.tr ?? '').join('\n'), 'تم نسخ الترجمة'),
                        icon: const Icon(Icons.translate),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ======================= ترجمة صورة من المعرض =======================
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  String _src = 'auto';
  late String _tgt;
  XFile? _file;
  Size? _size;
  List<OcrBlock> _blocks = [];
  bool _busy = false;
  String _status = '';
  String? _err, _eff;
  final Map<TextRecognitionScript, TextRecognizer> _recs = {};
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _tgt = app.tgt;
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  @override
  void dispose() {
    _run++;
    for (final r in _recs.values) {
      r.close();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 92,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      final img = await decodeImageFromList(bytes);
      final size = Size(img.width.toDouble(), img.height.toDouble());
      img.dispose();
      if (!mounted) return;
      setState(() {
        _file = x;
        _size = size;
        _blocks = [];
        _err = null;
      });
      await _process();
    } catch (_) {
      if (mounted) setState(() => _err = 'تعذّر فتح الصورة');
    }
  }

  Future<void> _process() async {
    final f = _file;
    if (f == null) return;
    final id = ++_run;
    setState(() {
      _busy = true;
      _err = null;
      _blocks = [];
      _status = 'جارٍ قراءة النص من الصورة...';
    });
    try {
      final input = InputImage.fromFilePath(f.path);
      final scripts = _src == 'auto'
          ? <TextRecognitionScript>[
              TextRecognitionScript.latin,
              TextRecognitionScript.chinese,
              TextRecognitionScript.japanese,
              TextRecognitionScript.korean,
              _deva,
            ]
          : <TextRecognitionScript>[scriptFor(_src)!];
      RecognizedText? best;
      TextRecognitionScript? bestScript;
      for (final s in scripts) {
        final r = await (_recs[s] ??= TextRecognizer(script: s)).processImage(input);
        if (id != _run || !mounted) return;
        if (best == null || r.text.length > best.text.length) {
          best = r;
          bestScript = s;
        }
        if (_src == 'auto' && s == TextRecognitionScript.latin && r.text.trim().length >= 12) {
          break;
        }
      }
      if (best == null || best.text.trim().isEmpty) {
        setState(() {
          _busy = false;
          _err = 'لم يتم العثور على نص في الصورة';
        });
        return;
      }
      String? eff = _src == 'auto' ? await Tr.detect(best.text) : _src;
      if (eff == null) {
        if (bestScript == TextRecognitionScript.chinese) eff = 'zh';
        if (bestScript == TextRecognitionScript.japanese) eff = 'ja';
        if (bestScript == TextRecognitionScript.korean) eff = 'ko';
        if (bestScript == _deva) eff = 'hi';
      }
      if (eff == null) {
        setState(() {
          _busy = false;
          _err = 'تعذّر كشف لغة النص، اختر لغة المصدر يدويًا';
        });
        return;
      }
      final sep = (bestScript == TextRecognitionScript.chinese ||
              bestScript == TextRecognitionScript.japanese)
          ? ''
          : ' ';
      final blocks = <OcrBlock>[
        for (final b in best.blocks)
          if (b.text.trim().isNotEmpty)
            OcrBlock(b.boundingBox, b.text.replaceAll('\n', sep).trim(), b.lines.length),
      ];
      final tgt = _tgt;
      setState(() {
        _eff = eff;
        _blocks = blocks;
        _status = '';
      });
      if (eff == tgt) {
        setState(() => _busy = false);
        return;
      }
      if (!mounted) return;
      final ok = await ensureModels(context, eff, tgt);
      if (id != _run || !mounted) return;
      if (!ok) {
        setState(() {
          _busy = false;
          _err = 'حمّل حزم اللغات المطلوبة لإتمام الترجمة';
        });
        return;
      }
      for (var i = 0; i < blocks.length; i++) {
        if (id != _run || !mounted) return;
        setState(() => _status = 'جارٍ الترجمة ${i + 1}/${blocks.length}');
        try {
          blocks[i].tr = await Tr.translate(blocks[i].text, eff, tgt);
        } catch (_) {}
        if (!mounted) return;
        setState(() {});
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = 'حدث خطأ أثناء معالجة الصورة';
        });
      }
    }
  }

  String get _orig => _blocks.map((b) => b.text).join('\n\n');
  String get _trans => _blocks.map((b) => b.tr ?? '').where((t) => t.isNotEmpty).join('\n\n');

  Widget _imageTab() {
    final s = _size!;
    return InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: s.width,
            height: s.height,
            child: Stack(
              children: [
                Positioned.fill(child: Image.file(File(_file!.path), fit: BoxFit.fill)),
                Positioned.fill(child: OverlayLayer(blocks: _blocks)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _textTab(String t, String? lang) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: SelectableText(
                t.isEmpty ? '—' : t,
                textDirection: dirOf(t),
                style: const TextStyle(fontSize: 18, height: 1.5),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'نسخ',
              icon: const Icon(Icons.copy),
              onPressed: t.isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: t));
                      if (mounted) toast(context, 'تم النسخ');
                    },
            ),
            IconButton(
              tooltip: 'مشاركة',
              icon: const Icon(Icons.share),
              onPressed: t.isEmpty ? null : () => Share.share(t),
            ),
            IconButton(
              tooltip: 'نطق',
              icon: const Icon(Icons.volume_up),
              onPressed: (t.isEmpty || lang == null)
                  ? null
                  : () async {
                      final ok = await Voice.speak(t, lang);
                      if (!ok && mounted) {
                        toast(context, 'صوت ${langName(lang)} غير متوفر على جهازك');
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ترجمة صورة'),
        actions: [
          IconButton(
            tooltip: 'اختيار صورة',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: _busy ? null : _pick,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: LangBar(
              src: _src,
              tgt: _tgt,
              auto: true,
              srcOnly: ocrSources,
              onSrc: (c) {
                setState(() => _src = c);
                _process();
              },
              onTgt: (c) {
                setState(() => _tgt = c);
                _process();
              },
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty)
            Padding(padding: const EdgeInsets.all(4), child: Text(_status)),
          if (_err != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(_err!),
              ),
            ),
          Expanded(
            child: _file == null || _size == null
                ? Center(
                    child: FilledButton.icon(
                      onPressed: _pick,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('اختيار صورة من المعرض'),
                    ),
                  )
                : DefaultTabController(
                    length: 3,
                    child: Column(
                      children: [
                        const TabBar(tabs: [
                          Tab(text: 'الصورة'),
                          Tab(text: 'النص الأصلي'),
                          Tab(text: 'الترجمة'),
                        ]),
                        Expanded(
                          child: TabBarView(
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              _imageTab(),
                              _textTab(_orig, _eff),
                              _textTab(_trans, _tgt),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
