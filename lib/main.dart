import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core.dart';
import 'image_pages.dart';
import 'library_pages.dart';
import 'text_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await app.load();
  runApp(const TranslatorApp());
}

ThemeData _theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorSchemeSeed: const Color(0xFF3F51B5),
      brightness: b,
    );

class TranslatorApp extends StatelessWidget {
  const TranslatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => MaterialApp(
        title: 'المترجم',
        debugShowCheckedModeBanner: false,
        themeMode: app.themeMode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Home(),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المترجم'),
        actions: [
          IconButton(
            tooltip: 'الوضع الليلي / النهاري',
            icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () => app.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
          ),
        ],
      ),
      body: IndexedStack(
        index: _i,
        children: const [TextPage(), ImageHub(), LibraryPage(), LanguagesPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _i,
        onDestinationSelected: (v) => setState(() => _i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.translate), label: 'ترجمة'),
          NavigationDestination(icon: Icon(Icons.photo_camera_outlined), label: 'صورة'),
          NavigationDestination(icon: Icon(Icons.history), label: 'المحفوظات'),
          NavigationDestination(icon: Icon(Icons.language), label: 'اللغات'),
        ],
      ),
    );
  }
}
