import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

const _verifierVersion = 'argon2id-v1';
const _saltLength = 16;
const _hashLength = 32;

Future<List<int>> _derive(String password, List<int> salt) =>
    Isolate.run(() async {
      final key = await Argon2id(
        parallelism: 1,
        memory: 19456,
        iterations: 2,
        hashLength: _hashLength,
      ).deriveKeyFromPassword(password: password, nonce: salt);
      return key.extractBytes();
    });

Future<String> createPasswordVerifier(String password) async {
  final random = Random.secure();
  final salt = List<int>.generate(_saltLength, (_) => random.nextInt(256));
  final hash = await _derive(password, salt);
  return '$_verifierVersion:${base64Encode(salt)}:${base64Encode(hash)}';
}

Future<bool> matchesPasswordVerifier(String password, String? verifier) async {
  List<int>? salt;
  List<int>? expected;
  final parts = verifier?.split(':');
  if (parts != null && parts.length == 3 && parts[0] == _verifierVersion) {
    try {
      final decodedSalt = base64Decode(parts[1]);
      final decodedHash = base64Decode(parts[2]);
      if (decodedSalt.length == _saltLength &&
          decodedHash.length == _hashLength) {
        salt = decodedSalt;
        expected = decodedHash;
      }
    } on FormatException {
      // Treat corrupt or unsupported verifiers like an unknown account.
    }
  }

  final actual = await _derive(password, salt ?? List.filled(_saltLength, 0));
  final expectedBytes = expected ?? List<int>.filled(_hashLength, 0);
  var difference = 0;
  for (var i = 0; i < _hashLength; i++) {
    difference |= actual[i] ^ expectedBytes[i];
  }
  return expected != null && difference == 0;
}
