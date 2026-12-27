import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

// ======================= السجل والمفضلة =======================
class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: 'السجل'), Tab(text: 'المفضلة')]),
          Expanded(
            child: ListenableBuilder(
              listenable: app,
              builder: (context, _) => TabBarView(
                children: [
                  _Items(items: app.history, history: true),
                  _Items(items: app.favorites, history: false),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Items extends StatelessWidget {
  const _Items({required this.items, required this.history});
  final List<Entry> items;
  final bool history;

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('مسح السجل'),
        content: const Text('هل تريد حذف كل الترجمات السابقة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok == true) app.clearHistory();
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(
        child: Text(history ? 'لا توجد ترجمات سابقة' : 'لا توجد ترجمات مفضلة'),
      );
    }
    return Column(
      children: [
        if (history)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => _confirmClear(context),
              icon: const Icon(Icons.delete_sweep_outlined),
              label: const Text('مسح الكل'),
            ),
          ),
        Expanded(
          child: ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final e = items[i];
              return ListTile(
                isThreeLine: true,
                title: Text(e.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: dirOf(e.text)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.result,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textDirection: dirOf(e.result),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.primary)),
                    Text('${langName(e.src)} ← ${langName(e.tgt)}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'المفضلة',
                      icon: Icon(app.isFav(e) ? Icons.star : Icons.star_border),
                      onPressed: () => app.toggleFav(e),
                    ),
                    IconButton(
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        if (history) {
                          app.removeHistory(e);
                        } else {
                          app.toggleFav(e);
                        }
                      },
                    ),
                  ],
                ),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: e.result));
                  if (context.mounted) toast(context, 'تم نسخ الترجمة');
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

// ======================= إدارة اللغات =======================
class LanguagesPage extends StatefulWidget {
  const LanguagesPage({super.key});

  @override
  State<LanguagesPage> createState() => _LanguagesPageState();
}

class _LanguagesPageState extends State<LanguagesPage> {
  final Map<String, bool> _have = {};
  final Set<String> _working = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    modelsRev.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    modelsRev.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final codes = kCodes;
    final res = await Future.wait<bool>(codes.map((c) async {
      try {
        return await Tr.mgr.isModelDownloaded(c);
      } catch (_) {
        return false;
      }
    }));
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < codes.length; i++) {
        _have[codes[i]] = res[i];
      }
      _loading = false;
    });
  }

  Future<void> _toggle(String c) async {
    final has = _have[c] ?? false;
    if (has && c == 'en') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('حذف الإنجليزية'),
          content: const Text(
              'الإنجليزية ضرورية للترجمة بين اللغات الأخرى. هل تريد حذفها؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _working.add(c));
    final ok = has ? await Tr.delete(c) : await Tr.download(c);
    if (!mounted) return;
    setState(() => _working.remove(c));
    if (!ok) {
      toast(context, has ? 'تعذّر الحذف' : 'فشل التحميل، تأكد من اتصالك بالإنترنت');
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final n = _have.values.where((v) => v).length;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'الحزم المحمّلة: $n • المساحة التقريبية: ${n * 30} ميغابايت\n'
                'حجم كل لغة حوالي 30 ميغابايت (تقدير). التحميل يحتاج إنترنت مرة واحدة ثم تعمل اللغة بدون إنترنت.',
              ),
            ),
          ),
          for (final c in kCodes)
            ListTile(
              leading: Icon((_have[c] ?? false)
                  ? Icons.check_circle
                  : Icons.cloud_download_outlined),
              title: Text(langName(c)),
              subtitle: Text(
                  '${(_have[c] ?? false) ? 'محمّلة' : 'غير محمّلة'} • ≈ 30 ميغابايت'),
              trailing: _working.contains(c)
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(
                      tooltip: (_have[c] ?? false) ? 'حذف' : 'تحميل',
                      icon: Icon((_have[c] ?? false)
                          ? Icons.delete_outline
                          : Icons.download),
                      onPressed: () => _toggle(c),
                    ),
            ),
        ],
      ),
    );
  }
}
