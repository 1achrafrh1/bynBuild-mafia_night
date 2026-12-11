import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'models.dart';

class ScanInfo {
  ScanInfo(this.ip, this.port, this.slot, this.token);
  final String ip, slot, token;
  final int port;

  static ScanInfo? parse(String? raw) {
    if (raw == null) return null;
    final p = raw.trim().split('|');
    if (p.length != 5 || p[0] != kTag) return null;
    final port = int.tryParse(p[2]);
    if (port == null || p[1].isEmpty) return null;
    return ScanInfo(p[1], port, p[3], p[4]);
  }
}

class Client extends ChangeNotifier {
  Client(this.info) {
    key = randStr(Random.secure(), 16);
  }
  final ScanInfo info;
  late final String key;
  WebSocket? _ws;
  Timer? _retry;
  bool joined = false, connected = false, closing = false;
  String? fatal;
  String? toast;
  Map<String, dynamic>? st;

  Future<void> open() async {
    if (closing) return;
    try {
      final ws = await WebSocket.connect('ws://${info.ip}:${info.port}/ws').timeout(const Duration(seconds: 5));
      if (closing) {
        ws.close();
        return;
      }
      ws.pingInterval = const Duration(seconds: 5);
      _ws = ws;
      connected = true;
      ws.add(jsonEncode({'t': 'join', 'slot': info.slot, 'tok': info.token, 'key': key}));
      ws.listen(_onData, onDone: _onDone, onError: (_) => _onDone());
      notifyListeners();
    } catch (_) {
      connected = false;
      _scheduleRetry();
      notifyListeners();
    }
  }

  void _scheduleRetry() {
    if (closing || fatal != null) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 2), open);
  }

  void _onDone() {
    connected = false;
    _ws = null;
    notifyListeners();
    _scheduleRetry();
  }

  void _onData(dynamic data) {
    try {
      final m = jsonDecode(data as String) as Map<String, dynamic>;
      switch (m['t']) {
        case 'joined':
          joined = true;
        case 'err':
          if (m['fatal'] == true) {
            fatal = m['msg'] as String?;
            closing = true;
            _ws?.close();
          } else {
            toast = m['msg'] as String?;
          }
        case 'state':
          st = m;
      }
      notifyListeners();
    } catch (_) {}
  }

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  void sendName(String n) => _send({'t': 'name', 'name': n});
  void act(String target) => _send({'t': 'act', 'target': target});
  void vote(String target) => _send({'t': 'vote', 'target': target});

  void clearToast() => toast = null;

  void close() {
    closing = true;
    _retry?.cancel();
    try {
      _ws?.close();
    } catch (_) {}
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
