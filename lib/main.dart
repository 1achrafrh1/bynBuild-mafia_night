import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'host_ui.dart';
import 'models.dart';
import 'player_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: bg0,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'المافيا',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: accent,
        scaffoldBackgroundColor: bg0,
      ),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox()),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go(Widget page) {
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  Widget _big(String emoji, String title, String sub, List<Color> colors, VoidCallback f) {
    return GestureDetector(
      onTap: f,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: colors.first.withAlpha(110), blurRadius: 22, offset: const Offset(0, 8))],
        ),
        child: Row(children: [
          Text(emoji, style: const TextStyle(fontSize: 46)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 4),
              Text(sub, style: const TextStyle(fontSize: 13.5, color: Colors.white70, height: 1.4)),
            ]),
          ),
          const Icon(Icons.chevron_left_rounded, size: 32, color: Colors.white),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1238), bg0]),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(children: [
              const Spacer(),
              AnimatedBuilder(
                animation: _c,
                builder: (_, child) => Transform.translate(offset: Offset(0, -8 * _c.value), child: child),
                child: const Text('🎩', style: TextStyle(fontSize: 90)),
              ),
              const Text('المافيا',
                  style: TextStyle(fontSize: 52, fontWeight: FontWeight.w900, shadows: [Shadow(color: accent, blurRadius: 28)])),
              const SizedBox(height: 4),
              const Text('لعبة جماعية بدون إنترنت — عبر الواي فاي', style: TextStyle(color: Colors.white60)),
              const Spacer(),
              _big('🎙', 'المسير', 'افتح الغرفة، شغّل الـ Hotspot، ووزّع الأدوار', const [Color(0xFFB71C1C), Color(0xFFE53935)], () => _go(const HostPage())),
              const SizedBox(height: 14),
              _big('🎭', 'لاعب عادي', 'امسح الـ QR الخاص بك من هاتف المسير', const [Color(0xFF283593), Color(0xFF5C6BC0)], () => _go(const PlayerPage())),
              const Spacer(),
              const Padding(
                padding: EdgeInsets.only(bottom: 18),
                child: Text('من 4 إلى 8 لاعبين • مافيا · طبيب · محقق · مواطنون',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white38, fontSize: 12.5)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
