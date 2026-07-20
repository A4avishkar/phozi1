import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

class PkcePair {
  final String codeVerifier;
  final String codeChallenge;
  PkcePair(this.codeVerifier, this.codeChallenge);
}

PkcePair generatePkcePair() {
  final random = Random.secure();
  final codeVerifier = base64UrlEncode(List<int>.generate(64, (_) => random.nextInt(256)))
      .replaceAll('=', '');
  final codeChallenge = base64UrlEncode(sha256.convert(utf8.encode(codeVerifier)).bytes)
      .replaceAll('=', '');
  return PkcePair(codeVerifier, codeChallenge);
} 