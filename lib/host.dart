import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'models.dart';

class Slot {
  Slot(this.id, this.token);
  final String id;
  String token;
  String name = '';
  String? key;
  WebSocket? ws;
  Role role = Role.citizen;
  bool alive = true;
  String? pick;
  String? lastSave;
  bool selfSaved = false;
  String? vote;
  int wins = 0, games = 0;
  final List<Map<String, dynamic>> probes = [];

  bool get joined => key != null;
  bool get online => ws != null;
  bool get ready => joined && name.trim().isNotEmpty;
}

class Host extends ChangeNotifier {
  final _rnd = Random.secure();
  HttpServer? _server;
  int port = kPort;
  List<String> ips = [];
  String? ip;
  String? error;
  bool running = false;
  bool _dead = false;

  final slots = <Slot>[];
  int playerCount = 6, mafiaCount = 2;
  bool revealDead = false;
  String phase = 'lobby'; // lobby roles night morning day voteResult over
  int round = 0;
  bool voteOpen = false;
  String? winner;
  Map<String, dynamic>? night, dayRes;
  final log = <String>[];
  final history = <Map<String, dynamic>>[];
  bool _autoNight = false, _autoVote = false;

  // ------------------------------------------------------------------ setup

  int maxMafia(int n) => max(1, ((n - 1) / 2).floor());

  String _tok() => randStr(_rnd, 6);

  Future<void> start() async {
    for (var i = 0; i < playerCount; i++) {
      slots.add(Slot('p${i + 1}', _tok()));
    }
    await refreshIps();
    await _bind();
  }

  Future<void> _bind() async {
    for (var p = kPort; p < kPort + 10; p++) {
      try {
        final srv = await HttpServer.bind(InternetAddress.anyIPv4, p);
        if (_dead) {
          await srv.close(force: true);
          return;
        }
        _server = srv;
        port = p;
        running = true;
        error = null;
        _server!.listen(_onRequest, onError: (_) {});
        notifyListeners();
        return;
      } catch (_) {}
    }
    error = 'تعذر تشغيل الخادم على المنفذ $kPort';
    notifyListeners();
  }

  int _score(String a) => a.startsWith('192.168.') ? 3 : (a.startsWith('10.') || a.startsWith('172.') ? 2 : 1);

  Future<void> refreshIps() async {
    final found = <String>[];
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final i in ifs) {
        for (final a in i.addresses) {
          found.add(a.address);
        }
      }
    } catch (_) {}
    found.sort((a, b) => _score(b).compareTo(_score(a)));
    ips = found;
    if (ip == null || !ips.contains(ip)) ip = ips.isNotEmpty ? ips.first : null;
    if (!_dead) notifyListeners();
  }

  void selectIp(String v) {
    ip = v;
    notifyListeners();
  }

  Future<void> stop() async {
    _dead = true;
    for (final s in slots) {
      try {
        s.ws?.close();
      } catch (_) {}
    }
    try {
      await _server?.close(force: true);
    } catch (_) {}
  }

  String qrData(Slot s) => '$kTag|${ip ?? ''}|$port|${s.id}|${s.token}';

  void setPlayerCount(int n) {
    if (phase != 'lobby') return;
    n = n.clamp(4, 8).toInt();
    while (slots.length < n) {
      slots.add(Slot('p${slots.length + 1}', _tok()));
    }
    while (slots.length > n) {
      final s = slots.removeLast();
      try {
        s.ws?.close();
      } catch (_) {}
    }
    playerCount = n;
    mafiaCount = mafiaCount.clamp(1, maxMafia(n)).toInt();
    _push();
  }

  void setMafia(int m) {
    if (phase != 'lobby') return;
    mafiaCount = m.clamp(1, maxMafia(playerCount)).toInt();
    notifyListeners();
  }

  void setRevealDead(bool v) {
    revealDead = v;
    notifyListeners();
  }

  void rebind(Slot s, {bool clearName = true}) {
    try {
      s.ws?.close();
    } catch (_) {}
    s.ws = null;
    s.key = null;
    s.token = _tok();
    if (phase == 'lobby' && clearName) s.name = '';
    _push();
  }

  bool get allReady => slots.every((s) => s.ready);

  // ------------------------------------------------------------------ network

  Future<void> _onRequest(HttpRequest req) async {
    if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      WebSocket ws;
      try {
        ws = await WebSocketTransformer.upgrade(req);
      } catch (_) {
        return;
      }
      ws.pingInterval = const Duration(seconds: 5);
      Slot? bound;
      ws.listen((data) {
        try {
          final m = jsonDecode(data as String) as Map<String, dynamic>;
          if (m['t'] == 'join') {
            bound = _join(ws, m);
          } else {
            final b = bound;
            if (b != null) _handle(b, m);
          }
        } catch (_) {}
      }, onDone: () {
        final b = bound;
        if (b != null && b.ws == ws) {
          b.ws = null;
          if (!_dead) notifyListeners();
        }
      }, onError: (_) {});
    } else {
      try {
        req.response.statusCode = 200;
        req.response.write('Mafia host');
        await req.response.close();
      } catch (_) {}
    }
  }

  void _send(WebSocket ws, Map<String, dynamic> m) {
    try {
      ws.add(jsonEncode(m));
    } catch (_) {}
  }

  Slot? _slot(String? id) {
    for (final s in slots) {
      if (s.id == id) return s;
    }
    return null;
  }

  String _n(String? id) => _slot(id)?.name ?? '—';
  String nameOf(String? id) => _n(id);

  Slot? _join(WebSocket ws, Map<String, dynamic> m) {
    final s = _slot(m['slot'] as String?);
    if (s == null || s.token != m['tok']) {
      _send(ws, {'t': 'err', 'msg': 'رمز غير صالح، اطلب من المسير رمزًا جديدًا', 'fatal': true});
      ws.close();
      return null;
    }
    final key = m['key'] as String?;
    if (s.key == null) {
      s.key = key;
    } else if (s.key != key) {
      _send(ws, {'t': 'err', 'msg': 'هذا الرمز مستعمل من هاتف آخر', 'fatal': true});
      ws.close();
      return null;
    }
    final old = s.ws;
    s.ws = ws;
    if (old != null && old != ws) {
      try {
        old.close();
      } catch (_) {}
    }
    _send(ws, {'t': 'joined'});
    _push();
    return s;
  }

  void _err(Slot s, String msg) {
    final w = s.ws;
    if (w != null) _send(w, {'t': 'err', 'msg': msg});
  }

  void _handle(Slot s, Map<String, dynamic> m) {
    switch (m['t']) {
      case 'name':
        _setName(s, (m['name'] as String?) ?? '');
      case 'act':
        _onAct(s, m['target'] as String?);
      case 'vote':
        _onVote(s, m['target'] as String?);
    }
  }

  void _setName(Slot s, String raw) {
    var n = raw.trim();
    if (n.length > 14) n = n.substring(0, 14);
    if (n.isEmpty) return _err(s, 'اكتب اسمك');
    if (phase != 'lobby' && s.name.isNotEmpty) return _err(s, 'ما يمكنش تبدل الاسم دابا');
    for (final o in slots) {
      if (o != s && o.name.toLowerCase() == n.toLowerCase()) return _err(s, 'هذا الاسم مستعمل، اختر اسمًا آخر');
    }
    s.name = n;
    _push();
  }

  // ------------------------------------------------------------------ state

  void _push() {
    for (final s in slots) {
      final w = s.ws;
      if (w != null) _send(w, _stateFor(s));
    }
    if (!_dead) notifyListeners();
  }

  Map<String, dynamic> _stateFor(Slot s) {
    final over = phase == 'over';
    final started = phase != 'lobby';
    final st = <String, dynamic>{
      't': 'state',
      'phase': phase,
      'round': round,
      'winner': winner,
      'revealDead': revealDead,
      'you': {'id': s.id, 'name': s.name, 'alive': s.alive, 'role': started ? s.role.name : null},
      'players': [
        for (final p in slots)
          {
            'id': p.id,
            'name': p.name,
            'alive': p.alive,
            'joined': p.joined,
            if (over || (revealDead && started && !p.alive)) 'role': p.role.name,
          }
      ],
    };
    if (started && s.role == Role.mafia) {
      st['allies'] = [
        for (final p in slots)
          if (p != s && p.role == Role.mafia) {'id': p.id, 'name': p.name, 'alive': p.alive}
      ];
    }
    if (phase == 'night' && s.alive) {
      var kind = 'fake';
      var opts = <String>[];
      switch (s.role) {
        case Role.mafia:
          kind = 'kill';
          opts = [for (final p in slots) if (p.alive && p.role != Role.mafia) p.id];
        case Role.doctor:
          kind = 'save';
          opts = [for (final p in slots) if (p.alive && !(p == s && s.selfSaved) && p.id != s.lastSave) p.id];
        case Role.detective:
          kind = 'probe';
          opts = [for (final p in slots) if (p.alive && p != s) p.id];
        case Role.citizen:
          kind = 'fake';
          opts = [for (final p in slots) if (p.alive && p != s) p.id];
      }
      st['prompt'] = {'kind': kind, 'options': opts, 'picked': s.pick};
      if (s.role == Role.mafia) {
        String? ap;
        for (final p in slots) {
          if (p != s && p.role == Role.mafia && p.alive) ap = p.pick;
        }
        st['allyPick'] = ap;
      }
    }
    if (started && s.role == Role.detective) st['probes'] = s.probes;
    final nt = night;
    if (nt != null && (phase == 'morning' || phase == 'day' || phase == 'voteResult' || over)) {
      st['night'] = {'killed': nt['killed'], 'saved': nt['saved'] == true};
    }
    if (phase == 'day') {
      st['vote'] = {
        'open': voteOpen,
        'voted': s.vote,
        'options': s.alive ? [for (final p in slots) if (p.alive && p != s) p.id] : <String>[],
      };
    }
    final dr = dayRes;
    if (dr != null && (phase == 'voteResult' || over)) st['dayRes'] = {'out': dr['out'], 'tie': dr['tie']};
    return st;
  }

  // ------------------------------------------------------------------ game flow

  String? dealRoles() {
    if (!allReady) return 'لازم كل اللاعبين يتصلو ويكتبو أسماءهم';
    final roles = <Role>[
      for (var i = 0; i < mafiaCount; i++) Role.mafia,
      Role.doctor,
      Role.detective,
    ];
    while (roles.length < slots.length) {
      roles.add(Role.citizen);
    }
    roles.shuffle(_rnd);
    for (var i = 0; i < slots.length; i++) {
      final s = slots[i];
      s.role = roles[i];
      s.alive = true;
      s.pick = null;
      s.vote = null;
      s.lastSave = null;
      s.selfSaved = false;
      s.probes.clear();
    }
    round = 0;
    winner = null;
    night = null;
    dayRes = null;
    voteOpen = false;
    log.clear();
    log.add('🎲 لعبة جديدة: ${slots.length} لاعبين، ${mafiaCount} مافيا');
    log.add('الأدوار: ${slots.map((s) => '${s.name}=${s.role.ar}').join('، ')}');
    phase = 'roles';
    _push();
    return null;
  }

  void startNight() {
    if (phase != 'roles' && phase != 'voteResult') return;
    round++;
    for (final s in slots) {
      s.pick = null;
      s.vote = null;
    }
    night = null;
    dayRes = null;
    voteOpen = false;
    phase = 'night';
    _push();
  }

  void _onAct(Slot s, String? target) {
    if (phase != 'night' || !s.alive || target == null) return;
    final t = _slot(target);
    if (t == null || !t.alive) return;
    switch (s.role) {
      case Role.mafia:
        if (t.role == Role.mafia) return _err(s, 'ما يمكنش تقتل فرد من المافيا');
      case Role.doctor:
        if (t == s && s.selfSaved) return _err(s, 'استعملت حماية نفسك من قبل');
        if (t.id == s.lastSave) return _err(s, 'ما يمكنش تحمي نفس الشخص ليلتين متتاليتين');
      case Role.detective:
        if (t == s) return;
        s.probes.removeWhere((p) => p['round'] == round);
        s.probes.add({'name': t.name, 'mafia': t.role == Role.mafia, 'round': round});
      case Role.citizen:
        if (t == s) return;
    }
    s.pick = target;
    _push();
    _checkNightDone();
  }

  bool _nightDone() {
    for (final p in slots) {
      if (!p.alive || p.role == Role.citizen) continue;
      if (p.pick == null) return false;
    }
    return true;
  }

  void _checkNightDone() {
    if (phase != 'night' || _autoNight || !_nightDone()) return;
    _autoNight = true;
    Timer(const Duration(milliseconds: 1800), () {
      _autoNight = false;
      if (!_dead && phase == 'night' && _nightDone()) endNight();
    });
  }

  Slot? _byRole(Role r) {
    for (final s in slots) {
      if (s.role == r) return s;
    }
    return null;
  }

  String? _win() {
    final m = slots.where((p) => p.alive && p.role == Role.mafia).length;
    final o = slots.where((p) => p.alive && p.role != Role.mafia).length;
    if (m == 0) return 'town';
    if (m >= o) return 'mafia';
    return null;
  }

  void endNight() {
    if (phase != 'night') return;
    final picks = <String>[
      for (final m in slots)
        if (m.alive && m.role == Role.mafia && m.pick != null) m.pick!
    ];
    final target = picks.isEmpty ? null : picks[_rnd.nextInt(picks.length)];
    final doc = _byRole(Role.doctor), det = _byRole(Role.detective);
    final prot = (doc != null && doc.alive) ? doc.pick : null;
    final probeT = (det != null && det.alive) ? det.pick : null;
    String? killed;
    var saved = false;
    if (target != null) {
      if (prot == target) {
        saved = true;
      } else {
        killed = target;
        _slot(target)!.alive = false;
      }
    }
    if (doc != null && doc.alive) {
      doc.lastSave = prot;
      if (prot != null && prot == doc.id) doc.selfSaved = true;
    }
    final probeMafia = probeT == null ? null : _slot(probeT)!.role == Role.mafia;
    night = {
      'tried': target,
      'protected': prot,
      'killed': killed,
      'saved': saved,
      'probeTarget': probeT,
      'probeMafia': probeMafia,
    };
    log.add('— الليلة $round —');
    log.add('🔪 المافيا استهدفت: ${target == null ? 'لا أحد' : _n(target)}');
    log.add('🩺 الطبيب حمى: ${prot == null ? 'لا أحد' : _n(prot)}');
    log.add('🔎 المحقق سأل عن: ${probeT == null ? 'لا أحد' : '${_n(probeT)} → ${probeMafia == true ? 'نعم مافيا' : 'لا'}'}');
    log.add(killed != null
        ? '💀 مات: ${_n(killed)} (${_slot(killed)!.role.ar})'
        : (saved ? '✅ لا أحد مات، الطبيب أنقذ ${_n(target)}' : '✅ لا أحد مات'));
    winner = _win();
    phase = 'morning';
    _push();
  }

  void afterMorning() {
    if (phase != 'morning') return;
    if (winner != null) {
      _finish();
      return;
    }
    phase = 'day';
    voteOpen = false;
    _push();
  }

  void openVote() {
    if (phase != 'day' || voteOpen) return;
    for (final s in slots) {
      s.vote = null;
    }
    voteOpen = true;
    _push();
  }

  void _onVote(Slot s, String? target) {
    if (phase != 'day' || !voteOpen || !s.alive || target == null || target == s.id) return;
    final t = _slot(target);
    if (t == null || !t.alive) return;
    s.vote = target;
    _push();
    if (_autoVote) return;
    if (slots.where((p) => p.alive).every((p) => p.vote != null)) {
      _autoVote = true;
      Timer(const Duration(milliseconds: 1500), () {
        _autoVote = false;
        if (!_dead && phase == 'day' && voteOpen) endVote();
      });
    }
  }

  Map<String, int> tally() {
    final t = <String, int>{};
    for (final p in slots) {
      if (p.alive && p.vote != null) t[p.vote!] = (t[p.vote!] ?? 0) + 1;
    }
    return t;
  }

  void endVote() {
    if (phase != 'day' || !voteOpen) return;
    final t = tally();
    String? out;
    var tie = false;
    if (t.isNotEmpty) {
      final top = t.values.reduce((a, b) => a > b ? a : b);
      final tops = t.entries.where((e) => e.value == top).toList();
      if (tops.length == 1) {
        out = tops.first.key;
      } else {
        tie = true;
      }
    }
    if (out != null) _slot(out)!.alive = false;
    dayRes = {'out': out, 'tie': tie, 'tally': t};
    log.add('— النهار $round —');
    log.add('🗳 الأصوات: ${t.isEmpty ? 'لا أحد صوّت' : t.entries.map((e) => '${_n(e.key)}=${e.value}').join('، ')}');
    log.add(out != null ? '🚪 خرج: ${_n(out)} (${_slot(out)!.role.ar})' : '🤝 تعادل، لم يخرج أحد');
    voteOpen = false;
    winner = _win();
    phase = 'voteResult';
    _push();
  }

  void afterVote() {
    if (phase != 'voteResult') return;
    if (winner != null) {
      _finish();
    } else {
      startNight();
    }
  }

  void _finish() {
    phase = 'over';
    voteOpen = false;
    for (final s in slots) {
      s.games++;
      final mafiaSide = s.role == Role.mafia;
      if ((winner == 'mafia') == mafiaSide) s.wins++;
    }
    log.add(winner == 'mafia' ? '🏁 فازت المافيا' : '🏁 فاز المواطنون');
    history.add({
      'winner': winner,
      'rounds': round,
      'players': [for (final s in slots) {'name': s.name, 'role': s.role.name, 'alive': s.alive}],
      'log': List<String>.from(log),
    });
    _push();
  }

  void newGame() {
    if (phase != 'over') return;
    dealRoles();
  }

  void backToLobby() {
    phase = 'lobby';
    winner = null;
    night = null;
    dayRes = null;
    for (final s in slots) {
      s.alive = true;
      s.pick = null;
      s.vote = null;
    }
    _push();
  }
}
