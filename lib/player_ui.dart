import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'client.dart';
import 'models.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  Client? _cl;
  bool _handled = false, _timedOut = false;
  Timer? _timer;
  final MobileScannerController _sc = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  @override
  void initState() {
    super.initState();
    _wake(true);
  }

  Future<void> _wake(bool on) async {
    try {
      if (on) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _wake(false);
    _timer?.cancel();
    _cl?.removeListener(_onClient);
    _cl?.dispose();
    _sc.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_handled) return;
    for (final b in cap.barcodes) {
      final info = ScanInfo.parse(b.rawValue);
      if (info != null) {
        _handled = true;
        _sc.stop();
        _begin(info);
        return;
      }
    }
  }

  void _begin(ScanInfo info) {
    final c = Client(info)..addListener(_onClient);
    setState(() {
      _cl = c;
      _timedOut = false;
    });
    c.open();
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 12), () {
      if (mounted && _cl != null && !_cl!.joined && _cl!.fatal == null) setState(() => _timedOut = true);
    });
  }

  void _onClient() {
    if (!mounted) return;
    final c = _cl;
    if (c != null && c.toast != null) {
      final t = c.toast!;
      c.clearToast();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
    setState(() {});
  }

  void _rescan() {
    _timer?.cancel();
    _cl?.removeListener(_onClient);
    _cl?.dispose();
    setState(() {
      _cl = null;
      _handled = false;
      _timedOut = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _cl;
    Widget body;
    if (c == null) {
      body = _scan();
    } else if (c.fatal != null) {
      body = _msg('⚠️', c.fatal!, 'مسح من جديد', _rescan);
    } else if (!c.joined) {
      body = _timedOut
          ? _msg('📡', 'تعذر الاتصال بالمسير.\nتأكد أن هاتفك متصل بنقطة اتصال المسير.', 'مسح من جديد', _rescan)
          : const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 16), Text('جاري الاتصال...')]));
    } else {
      body = GameView(cl: c);
    }
    return Scaffold(
      backgroundColor: bg0,
      appBar: c != null && c.joined && c.fatal == null ? null : AppBar(backgroundColor: bg1, title: const Text('🎭 لاعب')),
      body: SafeArea(child: body),
    );
  }

  Widget _msg(String icon, String text, String btn, VoidCallback f) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(icon, style: const TextStyle(fontSize: 60)),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, height: 1.6)),
            const SizedBox(height: 18),
            FilledButton(onPressed: f, child: Text(btn)),
          ]),
        ),
      );

  Widget _scan() {
    return Stack(children: [
      MobileScanner(
        controller: _sc,
        onDetect: _onDetect,
        errorBuilder: (context, error, child) => const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('تعذر فتح الكاميرا.\nتأكد من منح إذن الكاميرا للتطبيق.', textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
          ),
        ),
      ),
      Center(
        child: Container(
          width: 250,
          height: 250,
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFFFD740), width: 4),
            borderRadius: BorderRadius.circular(24),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 40,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(16)),
          child: const Text('وجّه الكاميرا نحو الـ QR الخاص بك في هاتف المسير', textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
        ),
      ),
    ]);
  }
}

// ======================================================================= game

class GameView extends StatelessWidget {
  const GameView({super.key, required this.cl});
  final Client cl;

  List<Map<String, dynamic>> _players(Map<String, dynamic> st) => (st['players'] as List).cast<Map<String, dynamic>>();

  String _nm(Map<String, dynamic> st, String? id) {
    for (final p in _players(st)) {
      if (p['id'] == id) return p['name'] as String;
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final st = cl.st;
    if (st == null) return const Center(child: CircularProgressIndicator());
    final you = st['you'] as Map<String, dynamic>;
    final name = (you['name'] as String?) ?? '';
    if (name.isEmpty) return _NameEntry(cl: cl);
    final phase = st['phase'] as String;
    final alive = you['alive'] == true;
    final role = you['role'] == null ? null : roleOf(you['role'] as String?);
    Widget body;
    switch (phase) {
      case 'lobby':
        final n = _players(st).where((p) => p['joined'] == true && (p['name'] as String).isNotEmpty).length;
        body = _center('✅', 'مرحبًا $name', 'تم الاتصال. في انتظار المسير ليوزع الأدوار...\nاللاعبون الجاهزون: $n/${_players(st).length}',
            extra: TextButton(onPressed: () => _rename(context, name), child: const Text('تغيير الاسم')));
      case 'roles':
        body = Center(child: _RoleCard(role: role ?? Role.citizen, allies: _allies(st)));
      case 'night':
        body = _night(context, st, alive, role);
      case 'morning':
        body = _morning(st, you);
      case 'day':
        body = _day(st, alive);
      case 'voteResult':
        final dr = st['dayRes'] as Map<String, dynamic>?;
        final out = dr?['out'] as String?;
        body = out != null
            ? _center('🚪', 'خرج من اللعبة: ${_nm(st, out)}', _roleLine(st, out) ?? 'قرر الجمهور.')
            : _center('🤝', 'تعادل في التصويت', 'لم يخرج أحد.');
      case 'over':
        body = _over(st);
      default:
        body = const SizedBox();
    }
    return Column(children: [
      Container(
        color: bg1,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Text(alive ? '❤️' : '💀', style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
          if (!cl.connected) const Text('🟠 إعادة الاتصال...', style: TextStyle(fontSize: 12, color: Colors.orangeAccent)),
          if (role != null)
            TextButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => Dialog(backgroundColor: Colors.transparent, child: _RoleCard(role: role, allies: _allies(st), compact: true)),
              ),
              icon: const Icon(Icons.visibility_rounded, size: 18),
              label: const Text('دوري'),
            ),
        ]),
      ),
      Expanded(child: body),
    ]);
  }

  List<String> _allies(Map<String, dynamic> st) {
    final a = st['allies'] as List?;
    if (a == null) return [];
    return [for (final m in a.cast<Map<String, dynamic>>()) '${m['name']}${m['alive'] == true ? '' : ' (ميت)'}'];
  }

  String? _roleLine(Map<String, dynamic> st, String id) {
    if (st['revealDead'] != true) return null;
    for (final p in _players(st)) {
      if (p['id'] == id && p['role'] != null) return 'كان دوره: ${roleOf(p['role'] as String?).ar}';
    }
    return null;
  }

  Widget _center(String icon, String title, String sub, {Widget? extra}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(icon, style: const TextStyle(fontSize: 64)),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, height: 1.6, color: Colors.white70)),
            if (extra != null) extra,
          ]),
        ),
      );

  void _rename(BuildContext context, String cur) {
    final c = TextEditingController(text: cur);
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('تغيير الاسم'),
        content: TextField(controller: c, maxLength: 14, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              cl.sendName(c.text);
              Navigator.pop(d);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- night

  Widget _night(BuildContext context, Map<String, dynamic> st, bool alive, Role? role) {
    if (!alive) return _center('💀', 'أنت خارج اللعبة', 'الليل جارٍ... تابع كمتفرج.');
    final pr = st['prompt'] as Map<String, dynamic>?;
    if (pr == null) return _center('🌙', 'الليل...', 'انتظر.');
    final kind = pr['kind'] as String;
    final opts = (pr['options'] as List).cast<String>();
    final picked = pr['picked'] as String?;
    final title = switch (kind) {
      'kill' => '🔪 من تريد أن تقتل؟',
      'save' => '🩺 من تريد أن تحمي؟',
      'probe' => '🔎 عن من تريد أن تسأل: هل هو مافيا؟',
      _ => '🌙 اختر من تشك فيه',
    };
    final extras = <Widget>[];
    if (kind == 'kill') {
      final ap = st['allyPick'] as String?;
      final al = _allies(st);
      if (al.isNotEmpty) {
        extras.add(Text('زميلك: ${al.join('، ')}${ap != null ? '\nاختياره: ${_nm(st, ap)}' : '\nلم يختر بعد'}',
            textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8A80), height: 1.5)));
      }
    }
    if (kind == 'probe') {
      final probes = (st['probes'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      for (final p in probes) {
        if (p['round'] == st['round']) {
          extras.add(Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0x3342A5F5), borderRadius: BorderRadius.circular(14)),
            child: Text('النتيجة: ${p['name']} ← ${p['mafia'] == true ? 'نعم، مافيا 🔪' : 'لا، ليس مافيا ✅'}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          ));
        }
      }
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      ...extras,
      const SizedBox(height: 10),
      for (final id in opts) _pickBtn(_nm(st, id), id == picked, () => cl.act(id)),
      if (picked != null)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text('✓ تم الاختيار — يمكنك التغيير قبل نهاية الليل', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF69F0AE))),
        ),
    ]);
  }

  Widget _pickBtn(String t, bool sel, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: sel ? accent.withAlpha(90) : null,
            foregroundColor: Colors.white,
            side: BorderSide(color: sel ? accent : Colors.white24, width: sel ? 2.5 : 1.2),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: f,
          child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
      );

  // ---------------------------------------------------------------- morning / day

  Widget _morning(Map<String, dynamic> st, Map<String, dynamic> you) {
    final n = st['night'] as Map<String, dynamic>?;
    final killed = n?['killed'] as String?;
    final saved = n?['saved'] == true;
    if (killed == null) {
      return _center('☀️', 'صباح الخير!', saved ? 'لا أحد مات.\n🛡 نجا شخص من محاولة اغتيال بفضل الطبيب!' : 'مرت الليلة بسلام، لا أحد مات.');
    }
    final me = killed == you['id'];
    return _center('💀', me ? 'لقد قُتلت هذه الليلة' : 'مات: ${_nm(st, killed)}', me ? 'أنت الآن خارج اللعبة، تابع كمتفرج.' : (_roleLine(st, killed) ?? 'قتلته المافيا هذه الليلة.'));
  }

  Widget _day(Map<String, dynamic> st, bool alive) {
    final v = st['vote'] as Map<String, dynamic>?;
    final open = v?['open'] == true;
    if (!open) {
      return _center('🗣', 'وقت النقاش', 'ناقشوا من تشكون فيه. المسير سيفتح التصويت.',
          extra: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final p in _players(st))
                Chip(
                  label: Text(p['name'] as String, style: TextStyle(decoration: p['alive'] == true ? null : TextDecoration.lineThrough)),
                  backgroundColor: p['alive'] == true ? bg1 : Colors.black26,
                ),
            ]),
          ));
    }
    if (!alive) return _center('🗳', 'التصويت جارٍ', 'أنت خارج اللعبة، لا يمكنك التصويت.');
    final opts = (v?['options'] as List?)?.cast<String>() ?? <String>[];
    final voted = v?['voted'] as String?;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('🗳 من تريد إخراجه؟', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      for (final id in opts) _pickBtn(_nm(st, id), id == voted, () => cl.vote(id)),
      if (voted != null)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('✓ تم تسجيل صوتك — يمكنك التغيير', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF69F0AE))),
        ),
    ]);
  }

  Widget _over(Map<String, dynamic> st) {
    final w = st['winner'] as String?;
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(child: Text(w == 'mafia' ? '🔪' : '🏆', style: const TextStyle(fontSize: 70))),
      Text(w == 'mafia' ? 'فازت المافيا!' : 'فاز المواطنون!',
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
      const SizedBox(height: 16),
      for (final p in _players(st))
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: bg1, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Text(p['alive'] == true ? '❤️' : '💀'),
            const SizedBox(width: 10),
            Expanded(child: Text(p['name'] as String, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            Text('${roleOf(p['role'] as String?).emoji} ${roleOf(p['role'] as String?).ar}',
                style: TextStyle(color: roleOf(p['role'] as String?).color, fontWeight: FontWeight.w800)),
          ]),
        ),
      const SizedBox(height: 10),
      const Text('في انتظار المسير لبدء لعبة جديدة...', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
    ]);
  }
}

// ============================================================ small widgets

class _NameEntry extends StatefulWidget {
  const _NameEntry({required this.cl});
  final Client cl;
  @override
  State<_NameEntry> createState() => _NameEntryState();
}

class _NameEntryState extends State<_NameEntry> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('✅', style: TextStyle(fontSize: 60)),
          const SizedBox(height: 8),
          const Text('تم الاتصال بالمسير', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text('اكتب اسمك الذي سيظهر للجميع', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 18),
          TextField(
            controller: _c,
            maxLength: 14,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              filled: true,
              fillColor: bg1,
              hintText: 'اسمك',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onSubmitted: (v) => widget.cl.sendName(v),
          ),
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14)),
            onPressed: () => widget.cl.sendName(_c.text),
            child: const Text('دخول', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}

class _RoleCard extends StatefulWidget {
  const _RoleCard({required this.role, required this.allies, this.compact = false});
  final Role role;
  final List<String> allies;
  final bool compact;
  @override
  State<_RoleCard> createState() => _RoleCardState();
}

class _RoleCardState extends State<_RoleCard> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.role;
    return GestureDetector(
      onTapDown: (_) => setState(() => _show = true),
      onTapUp: (_) => setState(() => _show = false),
      onTapCancel: () => setState(() => _show = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.all(22),
        padding: const EdgeInsets.all(26),
        width: 320,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _show ? [r.color.withAlpha(220), bg1] : const [Color(0xFF2A2A3A), Color(0xFF15151F)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: _show ? r.color : Colors.white24, width: 3),
          boxShadow: _show ? [BoxShadow(color: r.color.withAlpha(120), blurRadius: 30)] : const [],
        ),
        child: _show
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                Text(r.emoji, style: const TextStyle(fontSize: 70)),
                Text(r.ar, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Text(r.hint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.6)),
                if (r == Role.mafia && widget.allies.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(14)),
                    child: Text('🤝 زميلك في المافيا: ${widget.allies.join('، ')}',
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ],
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: const [
                Text('🎭', style: TextStyle(fontSize: 70)),
                SizedBox(height: 8),
                Text('اضغط مع الاستمرار\nلإظهار دورك', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.5)),
                SizedBox(height: 6),
                Text('تأكد أن لا أحد يرى شاشتك', style: TextStyle(color: Colors.white54, fontSize: 13)),
              ]),
      ),
    );
  }
}
