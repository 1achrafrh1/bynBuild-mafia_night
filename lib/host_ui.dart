import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'host.dart';
import 'models.dart';

class HostPage extends StatefulWidget {
  const HostPage({super.key});
  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  final Host host = Host();

  @override
  void initState() {
    super.initState();
    host.start();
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
    host.stop();
    host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('إيقاف الغرفة؟'),
            content: const Text('ستنقطع اتصالات كل اللاعبين.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم، أوقف')),
            ],
          ),
        );
        if (ok == true && mounted) Navigator.of(context).pop();
      },
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: bg1,
            title: const Text('🎙 المسير'),
            bottom: const TabBar(tabs: [Tab(text: 'الغرفة'), Tab(text: 'لائحة النتائج')]),
          ),
          body: TabBarView(children: [_RoomTab(host: host), _ScoreTab(host: host)]),
        ),
      ),
    );
  }
}

Widget _card(Widget child, {Color? color}) => Card(
      color: color ?? bg1,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );

class _RoomTab extends StatelessWidget {
  const _RoomTab({required this.host});
  final Host host;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: host,
      builder: (ctx, _) => ListView(
        padding: const EdgeInsets.all(12),
        children: host.phase == 'lobby' ? _lobby(ctx) : _game(ctx),
      ),
    );
  }

  // ------------------------------------------------------------ lobby

  List<Widget> _lobby(BuildContext ctx) {
    return [
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('📡 عنوان الغرفة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const Spacer(),
          IconButton(onPressed: host.refreshIps, icon: const Icon(Icons.refresh_rounded)),
        ]),
        SelectableText('${host.ip ?? 'غير متوفر'} : ${host.port}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF80D8FF))),
        if (host.error != null) Text(host.error!, style: const TextStyle(color: Colors.redAccent)),
        if (host.ips.length > 1)
          Wrap(spacing: 8, children: [
            for (final a in host.ips)
              ChoiceChip(label: Text(a, textDirection: TextDirection.ltr), selected: a == host.ip, onSelected: (_) => host.selectIp(a)),
          ]),
        const SizedBox(height: 6),
        const Text('شغّل نقطة الاتصال (Hotspot) من إعدادات هاتفك، ثم اضغط تحديث ↻ لتظهر العناوين. إلا تغيّر العنوان، الرموز تتحدث تلقائيًا.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.5)),
      ])),
      _card(Column(children: [
        Row(children: [
          const Expanded(child: Text('👥 عدد اللاعبين', style: TextStyle(fontWeight: FontWeight.w700))),
          IconButton(onPressed: () => host.setPlayerCount(host.playerCount - 1), icon: const Icon(Icons.remove_circle_outline)),
          Text('${host.playerCount}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          IconButton(onPressed: () => host.setPlayerCount(host.playerCount + 1), icon: const Icon(Icons.add_circle_outline)),
        ]),
        Row(children: [
          Expanded(
              child: Text('🔪 عدد المافيا (الأقصى ${host.maxMafia(host.playerCount)})',
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          IconButton(onPressed: () => host.setMafia(host.mafiaCount - 1), icon: const Icon(Icons.remove_circle_outline)),
          Text('${host.mafiaCount}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFFFF5252))),
          IconButton(onPressed: () => host.setMafia(host.mafiaCount + 1), icon: const Icon(Icons.add_circle_outline)),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('كشف دور اللاعب لما يموت'),
          value: host.revealDead,
          onChanged: host.setRevealDead,
        ),
      ])),
      for (var i = 0; i < host.slots.length; i++) _slotCard(ctx, host.slots[i], i),
      const SizedBox(height: 4),
      FilledButton.icon(
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: accent),
        onPressed: host.allReady
            ? () {
                final e = host.dealRoles();
                if (e != null) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e)));
              }
            : null,
        icon: const Icon(Icons.casino_rounded),
        label: Text(host.allReady ? 'توزيع الأدوار' : 'في انتظار اللاعبين (${host.slots.where((s) => s.ready).length}/${host.slots.length})',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 20),
    ];
  }

  void _bigQr(BuildContext ctx, Slot s, int i) {
    showDialog<void>(
      context: ctx,
      builder: (c) => Dialog(
        backgroundColor: bg1,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('اللاعب ${i + 1}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            QrImageView(
              data: host.qrData(s),
              size: 270,
              backgroundColor: Colors.white,
              padding: const EdgeInsets.all(10),
            ),
            const SizedBox(height: 10),
            const Text('يمسحه اللاعب من هاتفه بزر «لاعب عادي»', style: TextStyle(color: Colors.white60, fontSize: 12.5)),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
          ]),
        ),
      ),
    );
  }

  Widget _slotCard(BuildContext ctx, Slot s, int i) {
    return _card(Row(children: [
      CircleAvatar(
        backgroundColor: s.ready ? const Color(0xFF2E7D32) : (s.joined ? const Color(0xFFF9A825) : Colors.white24),
        child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.name.isEmpty ? (s.joined ? 'ينتظر كتابة الاسم...' : 'لم يتصل بعد') : s.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(
              s.joined ? (s.online ? '🟢 متصل' : '🟠 انقطع الاتصال') : 'اطلب منه مسح الـ QR',
              style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
          if (s.joined)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30), alignment: Alignment.centerRight),
              onPressed: () => host.rebind(s),
              child: const Text('إعادة فتح الرمز / طرد', style: TextStyle(fontSize: 12.5, color: Color(0xFFFF8A80))),
            ),
        ]),
      ),
      if (!s.joined)
        GestureDetector(
          onTap: () => _bigQr(ctx, s, i),
          child: QrImageView(
            data: host.qrData(s),
            size: 96,
            backgroundColor: Colors.white,
            padding: const EdgeInsets.all(5),
          ),
        ),
    ]));
  }

  // ------------------------------------------------------------ game

  String _pick(Slot s) => s.pick == null ? '… لم يختر بعد' : '← ${host.nameOf(s.pick)}';

  Widget _btn(String t, VoidCallback f, {Color? c}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: c ?? accent, padding: const EdgeInsets.symmetric(vertical: 15), minimumSize: const Size.fromHeight(0)),
          onPressed: f,
          child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      );

  List<Widget> _game(BuildContext ctx) {
    final out = <Widget>[];
    var title = '', sub = '';
    final body = <Widget>[];
    final btns = <Widget>[];
    switch (host.phase) {
      case 'roles':
        title = '🎭 تم توزيع الأدوار';
        sub = 'كل لاعب يشوف دوره على هاتفه (بالضغط المطوّل). ملي يكونو جاهزين ابدأ الليل.';
        btns.add(_btn('🌙 ابدأ الليل', host.startNight, c: const Color(0xFF3949AB)));
      case 'night':
        title = '🌙 الليل — الجولة ${host.round}';
        sub = 'المافيا والطبيب والمحقق كيختارو. الليل كيسالي وحدو ملي يكملو، ولا تقدر تنهيه بيدك.';
        for (final s in host.slots) {
          if (!s.alive) continue;
          if (s.role == Role.citizen) continue;
          body.add(Text('${s.role.emoji} ${s.name} (${s.role.ar}) ${_pick(s)}',
              style: TextStyle(color: s.pick == null ? Colors.white60 : s.role.color, fontSize: 15, fontWeight: FontWeight.w700)));
        }
        btns.add(_btn('⏭ إنهاء الليل الآن', host.endNight, c: const Color(0xFF455A64)));
      case 'morning':
        title = '☀️ الصباح — الجولة ${host.round}';
        final n = host.night ?? {};
        final killed = n['killed'] as String?;
        sub = killed != null ? '💀 مات: ${host.nameOf(killed)}' : '✅ لا أحد مات هذه الليلة';
        body.addAll([
          Text('🔪 المافيا استهدفت: ${n['tried'] == null ? 'لا أحد' : host.nameOf(n['tried'] as String?)}'),
          Text('🩺 الطبيب حمى: ${n['protected'] == null ? 'لا أحد' : host.nameOf(n['protected'] as String?)}'),
          if (n['saved'] == true) const Text('🛡 تم إنقاذ الضحية!', style: TextStyle(color: Color(0xFF69F0AE), fontWeight: FontWeight.w800)),
          Text(
              '🔎 المحقق سأل عن: ${n['probeTarget'] == null ? 'لا أحد' : '${host.nameOf(n['probeTarget'] as String?)} → ${n['probeMafia'] == true ? 'نعم مافيا' : 'لا'}'}'),
        ]);
        btns.add(_btn(host.winner != null ? '🏁 عرض النتيجة' : '🗣 ابدأ النهار والنقاش', host.afterMorning, c: const Color(0xFFF9A825)));
      case 'day':
        title = host.voteOpen ? '🗳 التصويت جارٍ — الجولة ${host.round}' : '🗣 النقاش — الجولة ${host.round}';
        sub = host.voteOpen ? 'اللاعبون يصوتون من هواتفهم. كيسالي وحدو ملي يصوتو الجميع.' : 'ناقشو، ملي تكونو جاهزين افتح التصويت.';
        if (host.voteOpen) {
          final t = host.tally();
          for (final s in host.slots) {
            if (!s.alive) continue;
            body.add(Text('${s.name}: ${s.vote == null ? '… لم يصوّت' : '← ${host.nameOf(s.vote)}'}   (${t[s.id] ?? 0} صوت)',
                style: TextStyle(color: s.vote == null ? Colors.white60 : Colors.white)));
          }
          btns.add(_btn('🔒 إغلاق التصويت الآن', host.endVote, c: const Color(0xFF455A64)));
        } else {
          btns.add(_btn('🗳 افتح التصويت', host.openVote, c: const Color(0xFF00897B)));
        }
      case 'voteResult':
        title = '📊 نتيجة التصويت';
        final r = host.dayRes ?? {};
        final o = r['out'] as String?;
        sub = o != null ? '🚪 خرج: ${host.nameOf(o)}' : '🤝 تعادل — لم يخرج أحد';
        final t = (r['tally'] as Map<String, int>?) ?? {};
        for (final e in t.entries) {
          body.add(Text('${host.nameOf(e.key)}: ${e.value} صوت'));
        }
        btns.add(_btn(host.winner != null ? '🏁 عرض النتيجة' : '🌙 الليل التالي', host.afterVote, c: const Color(0xFF3949AB)));
      case 'over':
        title = host.winner == 'mafia' ? '🔪 فازت المافيا!' : '🏆 فاز المواطنون!';
        sub = 'انتهت اللعبة بعد ${host.round} جولات.';
        btns.add(_btn('🔁 لعبة جديدة (نفس اللاعبين)', host.newGame, c: const Color(0xFF2E7D32)));
        btns.add(_btn('🏠 رجوع لغرفة الانتظار', host.backToLobby, c: const Color(0xFF455A64)));
    }
    out.add(_card(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(sub, style: const TextStyle(color: Colors.white70, height: 1.5)),
          if (body.isNotEmpty) const SizedBox(height: 10),
          ...body.map((w) => Padding(padding: const EdgeInsets.only(bottom: 4), child: w)),
          ...btns,
        ]),
        color: host.phase == 'night' ? const Color(0xFF1A1F4A) : bg1));
    out.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('👥 اللاعبون', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 8),
      for (final s in host.slots)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Text(s.alive ? '❤️' : '💀'),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.name,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      decoration: s.alive ? null : TextDecoration.lineThrough,
                      color: s.alive ? Colors.white : Colors.white38)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: s.role.color.withAlpha(50), borderRadius: BorderRadius.circular(12)),
              child: Text('${s.role.emoji} ${s.role.ar}', style: TextStyle(color: s.role.color, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
            const SizedBox(width: 8),
            Text(s.online ? '🟢' : '🔴', style: const TextStyle(fontSize: 11)),
          ]),
        ),
    ])));
    return out;
  }
}

class _ScoreTab extends StatelessWidget {
  const _ScoreTab({required this.host});
  final Host host;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: host,
      builder: (ctx, _) {
        final ranked = [...host.slots]..sort((a, b) => b.wins.compareTo(a.wins));
        return ListView(padding: const EdgeInsets.all(12), children: [
          _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('🏅 ترتيب اللاعبين', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 8),
            Row(children: const [
              Expanded(child: Text('اللاعب', style: TextStyle(color: Colors.white54))),
              SizedBox(width: 60, child: Text('انتصارات', style: TextStyle(color: Colors.white54, fontSize: 12))),
              SizedBox(width: 50, child: Text('ألعاب', style: TextStyle(color: Colors.white54, fontSize: 12))),
            ]),
            for (final s in ranked)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(child: Text(s.name.isEmpty ? '—' : s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  SizedBox(width: 60, child: Text('${s.wins}', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFFFD740)))),
                  SizedBox(width: 50, child: Text('${s.games}')),
                ]),
              ),
          ])),
          _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('📜 سجل اللعبة الحالية', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 8),
            if (host.log.isEmpty) const Text('لا يوجد سجل بعد.', style: TextStyle(color: Colors.white54)),
            for (final l in host.log)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(l,
                    style: TextStyle(
                        height: 1.45, fontWeight: l.startsWith('—') ? FontWeight.w900 : FontWeight.w500,
                        color: l.startsWith('—') ? const Color(0xFF80D8FF) : Colors.white)),
              ),
          ])),
          if (host.history.isNotEmpty)
            _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🗂 الألعاب السابقة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              for (var i = host.history.length - 1; i >= 0; i--)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('اللعبة ${i + 1} — ${host.history[i]['winner'] == 'mafia' ? 'فازت المافيا' : 'فاز المواطنون'}'),
                  subtitle: Text('${host.history[i]['rounds']} جولات'),
                  children: [
                    for (final l in (host.history[i]['log'] as List<String>))
                      Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(l, style: const TextStyle(fontSize: 13)))),
                  ],
                ),
            ])),
        ]);
      },
    );
  }
}
