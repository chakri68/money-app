/// ECMA-376 agile encryption of a synthetic `.xlsx`, for tests and the
/// fixture tool (MS-OFFCRYPTO 2.3.4.10–2.3.4.15). Deterministic for a
/// given [seed]; never used on real files.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:pointycastle/api.dart' show KeyParameter, ParametersWithIV;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';

import 'cfb_writer.dart';

Uint8List _cat(List<int> a, List<int> b) => Uint8List.fromList([...a, ...b]);

Uint8List _fit(List<int> b, int n) => Uint8List.fromList([for (var i = 0; i < n; i++) i < b.length ? b[i] : 0x36]);

Uint8List _pad16(List<int> b) => Uint8List.fromList([...b, ...List.filled((16 - b.length % 16) % 16, 0)]);

Uint8List _enc(List<int> key, List<int> iv, List<int> data) {
  final input = _pad16(data);
  final cbc = CBCBlockCipher(AESEngine())..init(true, ParametersWithIV(KeyParameter(Uint8List.fromList(key)), Uint8List.fromList(iv)));
  final out = Uint8List(input.length);
  for (var o = 0; o < input.length; o += 16) {
    cbc.processBlock(input, o, out, o);
  }
  return out;
}

Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

Uint8List _utf16(String s) => Uint8List.fromList([for (final u in s.codeUnits) ...[u & 0xFF, u >> 8]]);

/// [package] (an `.xlsx`) encrypted with [password]: a compound file with
/// `EncryptionInfo` (4.4, agile) and `EncryptedPackage`. [tamper] flips
/// one byte of the encrypted data after the HMAC is made.
Uint8List agileEncrypt(
  List<int> package,
  String password, {
  int spinCount = 1000,
  bool fakeSpin = false,
  String Function(String xml)? editXml,
  int seed = 7,
  bool tamper = false,
  int keyBits = 256,
  String hashName = 'SHA512',
}) {
  final rnd = Random(seed);
  List<int> random(int n) => [for (var i = 0; i < n; i++) rnd.nextInt(256)];
  final h = switch (hashName) { 'SHA1' => c.sha1, 'SHA256' => c.sha256, _ => c.sha512 };
  final hashSize = h.convert(const []).bytes.length;
  final keySalt = random(16), pwSalt = random(16), secret = random(keyBits ~/ 8);
  final verifier = random(16), hmacKey = random(hashSize);

  var hv = h.convert(_cat(pwSalt, _utf16(password))).bytes;
  // [fakeSpin]: declare [spinCount] but hash none (a fast test file).
  for (var i = 0; i < (fakeSpin ? 0 : spinCount); i++) {
    hv = h.convert(_cat(_u32(i), hv)).bytes;
  }
  Uint8List keyFor(List<int> block) => _fit(h.convert(_cat(hv, block)).bytes, keyBits ~/ 8);
  final encVerifierInput = _enc(keyFor(const [0xfe, 0xa7, 0xd2, 0x76, 0x3b, 0x4b, 0x9e, 0x79]), pwSalt, verifier);
  final encVerifierHash = _enc(keyFor(const [0xd7, 0xaa, 0x0f, 0x6d, 0x30, 0x61, 0x34, 0x4e]), pwSalt, h.convert(verifier).bytes);
  final encKey = _enc(keyFor(const [0x14, 0x6e, 0x0b, 0xe7, 0xab, 0xac, 0xd0, 0xd6]), pwSalt, secret);

  final pkg = BytesBuilder()..add((ByteData(8)..setUint64(0, package.length, Endian.little)).buffer.asUint8List());
  for (var seg = 0, o = 0; o < package.length; seg++, o += 4096) {
    final end = min(o + 4096, package.length);
    pkg.add(_enc(secret, _fit(h.convert(_cat(keySalt, _u32(seg))).bytes, 16), package.sublist(o, end)));
  }
  final encrypted = pkg.takeBytes();
  final hmac = c.Hmac(h, hmacKey).convert(encrypted).bytes;
  final encHmacKey = _enc(secret, _fit(h.convert(_cat(keySalt, const [0x5f, 0xb2, 0xad, 0x01, 0x0c, 0xb9, 0xe1, 0xf6])).bytes, 16), hmacKey);
  final encHmacValue = _enc(secret, _fit(h.convert(_cat(keySalt, const [0xa0, 0x67, 0x7f, 0x02, 0xb2, 0x2c, 0x84, 0x33])).bytes, 16), hmac);
  if (tamper) encrypted[encrypted.length - 1] ^= 0xFF;

  String b64(List<int> b) => base64.encode(b);
  final xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\r\n'
      '<encryption xmlns="http://schemas.microsoft.com/office/2006/encryption" '
      'xmlns:p="http://schemas.microsoft.com/office/2006/keyEncryptor/password" '
      'xmlns:c="http://schemas.microsoft.com/office/2006/keyEncryptor/certificate">'
      '<keyData saltSize="16" blockSize="16" keyBits="$keyBits" hashSize="$hashSize" cipherAlgorithm="AES" '
      'cipherChaining="ChainingModeCBC" hashAlgorithm="$hashName" saltValue="${b64(keySalt)}"/>'
      '<dataIntegrity encryptedHmacKey="${b64(encHmacKey)}" encryptedHmacValue="${b64(encHmacValue)}"/>'
      '<keyEncryptors><keyEncryptor uri="http://schemas.microsoft.com/office/2006/keyEncryptor/password">'
      '<p:encryptedKey spinCount="$spinCount" saltSize="16" blockSize="16" keyBits="$keyBits" hashSize="$hashSize" '
      'cipherAlgorithm="AES" cipherChaining="ChainingModeCBC" hashAlgorithm="$hashName" saltValue="${b64(pwSalt)}" '
      'encryptedVerifierHashInput="${b64(encVerifierInput)}" encryptedVerifierHashValue="${b64(encVerifierHash)}" '
      'encryptedKeyValue="${b64(encKey)}"/></keyEncryptor></keyEncryptors></encryption>';
  final info = BytesBuilder()
    ..add([4, 0, 4, 0, 0x40, 0, 0, 0])
    ..add(utf8.encode(editXml == null ? xml : editXml(xml)));
  return buildCfb({'EncryptionInfo': info.takeBytes(), 'EncryptedPackage': encrypted});
}
