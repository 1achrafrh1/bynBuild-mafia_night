import 'dart:math';

import 'package:flutter/material.dart';

enum Role { mafia, doctor, detective, citizen }

extension RoleX on Role {
  String get ar => switch (this) {
        Role.mafia => 'مافيا',
        Role.doctor => 'طبيب',
        Role.detective => 'محقق',
        Role.citizen => 'مواطن صالح',
      };
  String get emoji => switch (this) {
        Role.mafia => '🔪',
        Role.doctor => '🩺',
        Role.detective => '🔎',
        Role.citizen => '🙂',
      };
  Color get color => switch (this) {
        Role.mafia => const Color(0xFFE53935),
        Role.doctor => const Color(0xFF26A69A),
        Role.detective => const Color(0xFF42A5F5),
        Role.citizen => const Color(0xFFFFCA28),
      };
  String get hint => switch (this) {
        Role.mafia => 'في الليل تختار من تقتله. في النهار تتظاهر أنك بريء.',
        Role.doctor => 'في الليل تختار من تحميه من القتل. تحمي نفسك مرة واحدة فقط، ولا تحمي نفس الشخص ليلتين متتاليتين.',
        Role.detective => 'في الليل تسأل عن شخص تشك أنه مافيا، والنظام يجيبك بنعم أو لا.',
        Role.citizen => 'ليس لك قدرة ليلية. ناقش وصوّت في النهار لكشف المافيا.',
      };
}

Role roleOf(String? k) {
  for (final r in Role.values) {
    if (r.name == k) return r;
  }
  return Role.citizen;
}

const int kPort = 8080;
const String kTag = 'MAFIA1';

String randStr(Random r, int n) {
  const a = 'abcdefghjkmnpqrstuvwxyz23456789';
  return String.fromCharCodes(List<int>.generate(n, (_) => a.codeUnitAt(r.nextInt(a.length))));
}

const bg0 = Color(0xFF120B1F);
const bg1 = Color(0xFF1E1233);
const accent = Color(0xFFE53935);
