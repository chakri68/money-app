/// Password-protected `.xlsx` (ECMA-376 agile encryption, MS-OFFCRYPTO
/// 2.3.4.10–2.3.4.15): the compound file's `EncryptionInfo` (an XML
/// description) and `EncryptedPackage` (the zip, AES-CBC in 4 KiB
/// segments). The key comes from the password by the spun hash; the
/// verifier says whether the password is right; the data-integrity HMAC
/// says the package is undamaged. Standard (CryptoAPI) encryption is
/// refused (`unsupportedEncryption`).
///
/// The password is used here and nowhere else: never stored, logged, or
/// put in an exception (errors are enum values only).
library;

import 'dart:convert' show base64;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:pointycastle/api.dart' show KeyParameter, ParametersWithIV;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:xml/xml_events.dart';

import 'cfb.dart';
import 'grid.dart';

const _corrupt = StatementException(StatementError.corrupt);
const _unsupported = StatementException(StatementError.unsupportedEncryption);

// Block keys (MS-OFFCRYPTO 2.3.4.11–2.3.4.14).
const _blockVerifierInput = [0xfe, 0xa7, 0xd2, 0x76, 0x3b, 0x4b, 0x9e, 0x79];
const _blockVerifierHash = [0xd7, 0xaa, 0x0f, 0x6d, 0x30, 0x61, 0x34, 0x4e];
const _blockKey = [0x14, 0x6e, 0x0b, 0xe7, 0xab, 0xac, 0xd0, 0xd6];
const _blockHmacKey = [0x5f, 0xb2, 0xad, 0x01, 0x0c, 0xb9, 0xe1, 0xf6];
const _blockHmacValue = [0xa0, 0x67, 0x7f, 0x02, 0xb2, 0x2c, 0x84, 0x33];

/// Most hash iterations accepted (Office uses 100,000).
const maxSpinCount = 10000000;

/// Whether a compound file is an encrypted OOXML package.
bool isEncryptedPackage(CompoundFile cf) => cf.has('EncryptionInfo') && cf.has('EncryptedPackage');

c.Hash _hash(String? name) => switch (name?.toUpperCase().replaceAll('-', '')) {
      'SHA1' => c.sha1,
      'SHA256' => c.sha256,
      'SHA384' => c.sha384,
      'SHA512' => c.sha512,
      _ => throw _unsupported,
    };

Uint8List _b64(String? s) {
  if (s == null) throw _corrupt;
  try {
    return base64.decode(s.trim());
  } on FormatException {
    throw _corrupt;
  }
}

final class _KeyData {
  final Uint8List salt;
  final int blockSize, keyBits, hashSize;
  final c.Hash hash;
  const _KeyData(this.salt, this.blockSize, this.keyBits, this.hashSize, this.hash);
}

final class _Info {
  late _KeyData keyData;
  Uint8List? encryptedHmacKey, encryptedHmacValue;
  // The password key encryptor.
  Uint8List? pSalt, verifierInput, verifierHash, encryptedKey;
  int spinCount = 0, pKeyBits = 0, pBlockSize = 16, pHashSize = 0;
  c.Hash? pHash;
}

_Info _parseInfo(Uint8List info) {
  if (info.length < 8) throw _corrupt;
  final major = info[0] | (info[1] << 8), minor = info[2] | (info[3] << 8);
  if (!(major == 4 && minor == 4)) throw _unsupported; // 3.2/4.2 standard, 4.3 extensible
  final xml = String.fromCharCodes(Uint8List.sublistView(info, 8));
  if (xml.contains('<!DOCTYPE')) throw _corrupt;
  final out = _Info();
  var haveKeyData = false, havePassword = false;
  try {
    for (final e in parseEvents(xml)) {
      if (e is! XmlStartElementEvent) continue;
      String? a(String n) {
        for (final x in e.attributes) {
          if (x.localName == n) return x.value;
        }
        return null;
      }

      int num(String n) => int.tryParse(a(n) ?? '') ?? (throw _corrupt);
      switch (e.localName) {
        case 'keyData':
          if ((a('cipherAlgorithm') ?? '').toUpperCase() != 'AES' || a('cipherChaining') != 'ChainingModeCBC') throw _unsupported;
          out.keyData = _KeyData(_b64(a('saltValue')), num('blockSize'), num('keyBits'), num('hashSize'), _hash(a('hashAlgorithm')));
          haveKeyData = true;
        case 'dataIntegrity':
          out.encryptedHmacKey = _b64(a('encryptedHmacKey'));
          out.encryptedHmacValue = _b64(a('encryptedHmacValue'));
        case 'encryptedKey':
          if (a('encryptedKeyValue') == null) continue; // not the password encryptor
          if ((a('cipherAlgorithm') ?? '').toUpperCase() != 'AES' || a('cipherChaining') != 'ChainingModeCBC') throw _unsupported;
          out.spinCount = num('spinCount');
          out.pKeyBits = num('keyBits');
          out.pBlockSize = num('blockSize');
          out.pHashSize = num('hashSize');
          out.pHash = _hash(a('hashAlgorithm'));
          out.pSalt = _b64(a('saltValue'));
          out.verifierInput = _b64(a('encryptedVerifierHashInput'));
          out.verifierHash = _b64(a('encryptedVerifierHashValue'));
          out.encryptedKey = _b64(a('encryptedKeyValue'));
          havePassword = true;
      }
    }
  } on StatementException {
    rethrow;
  } on Exception {
    throw _corrupt;
  }
  if (!haveKeyData || !havePassword) throw _unsupported; // e.g. certificate-only
  if (out.spinCount < 0 || out.spinCount > maxSpinCount) throw _corrupt;
  for (final bits in [out.keyData.keyBits, out.pKeyBits]) {
    if (bits != 128 && bits != 192 && bits != 256) throw _unsupported;
  }
  if (out.keyData.blockSize != 16 || out.pBlockSize != 16) throw _unsupported;
  return out;
}

Uint8List _cat(List<int> a, List<int> b) => Uint8List(a.length + b.length)
  ..setAll(0, a)
  ..setAll(a.length, b);

/// [b] cut or padded (with [pad]) to [n] bytes.
Uint8List _fit(List<int> b, int n, {int pad = 0x36}) {
  final out = Uint8List(n);
  for (var i = 0; i < n; i++) {
    out[i] = i < b.length ? b[i] : pad;
  }
  return out;
}

Uint8List _aesCbcDecrypt(Uint8List key, Uint8List iv, Uint8List data) {
  if (data.length % 16 != 0) throw _corrupt;
  final cbc = CBCBlockCipher(AESEngine())..init(false, ParametersWithIV(KeyParameter(key), iv));
  final out = Uint8List(data.length);
  for (var o = 0; o < data.length; o += 16) {
    cbc.processBlock(data, o, out, o);
  }
  return out;
}

Uint8List _u32le(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

/// The decrypted `.xlsx` bytes of an encrypted package, opened with
/// [password]. Throws [StatementException]: `wrongPassword`,
/// `unsupportedEncryption`, or `corrupt` (a damaged package, or one whose
/// integrity check fails).
Uint8List decryptAgile(CompoundFile cf, String password) {
  final info = _parseInfo(cf.stream('EncryptionInfo') ?? (throw _corrupt));
  final package = cf.stream('EncryptedPackage') ?? (throw _corrupt);
  final h = info.pHash!;

  // H0 = H(salt + password); Hn = H(iterator + Hn-1).
  var hv = Uint8List.fromList(h.convert(_cat(info.pSalt!, utf16le(password))).bytes);
  final buf = Uint8List(4 + hv.length);
  final bd = buf.buffer.asByteData();
  for (var i = 0; i < info.spinCount; i++) {
    bd.setUint32(0, i, Endian.little);
    buf.setAll(4, hv);
    hv = Uint8List.fromList(h.convert(buf).bytes);
  }
  Uint8List keyFor(List<int> block) => _fit(h.convert(_cat(hv, block)).bytes, info.pKeyBits ~/ 8);

  final iv = _fit(info.pSalt!, info.pBlockSize);
  final input = _aesCbcDecrypt(keyFor(_blockVerifierInput), iv, info.verifierInput!);
  final inputHash = h.convert(Uint8List.sublistView(input, 0, info.pSalt!.length)).bytes;
  final expected = _aesCbcDecrypt(keyFor(_blockVerifierHash), iv, info.verifierHash!);
  if (expected.length < info.pHashSize || inputHash.length < info.pHashSize) throw _corrupt;
  var same = true;
  for (var i = 0; i < info.pHashSize; i++) {
    if (expected[i] != inputHash[i]) same = false;
  }
  if (!same) throw const StatementException(StatementError.wrongPassword);
  final secret = _fit(_aesCbcDecrypt(keyFor(_blockKey), iv, info.encryptedKey!), info.keyData.keyBits ~/ 8);

  // The data-integrity HMAC over the whole EncryptedPackage stream.
  final kd = info.keyData;
  if (info.encryptedHmacKey != null && info.encryptedHmacValue != null) {
    final iv1 = _fit(kd.hash.convert(_cat(kd.salt, _blockHmacKey)).bytes, kd.blockSize);
    final hmacKey = _fit(_aesCbcDecrypt(secret, iv1, info.encryptedHmacKey!), kd.hashSize);
    final iv2 = _fit(kd.hash.convert(_cat(kd.salt, _blockHmacValue)).bytes, kd.blockSize);
    final hmacValue = _fit(_aesCbcDecrypt(secret, iv2, info.encryptedHmacValue!), kd.hashSize);
    final actual = c.Hmac(kd.hash, hmacKey).convert(package).bytes;
    var ok = actual.length >= kd.hashSize;
    for (var i = 0; ok && i < kd.hashSize; i++) {
      if (actual[i] != hmacValue[i]) ok = false;
    }
    if (!ok) throw _corrupt;
  }

  if (package.length < 8) throw _corrupt;
  final pd = ByteData.sublistView(package);
  final size = pd.getUint32(0, Endian.little) + pd.getUint32(4, Endian.little) * 0x100000000;
  final data = Uint8List.sublistView(package, 8);
  if (size > data.length || size > maxUncompressedBytes) throw _corrupt;
  final out = Uint8List(data.length - data.length % 16);
  for (var seg = 0, o = 0; o < out.length; seg++, o += 4096) {
    final end = o + 4096 <= out.length ? o + 4096 : out.length;
    final segIv = _fit(kd.hash.convert(_cat(kd.salt, _u32le(seg))).bytes, kd.blockSize);
    out.setAll(o, _aesCbcDecrypt(secret, segIv, Uint8List.sublistView(data, o, end)));
  }
  if (size > out.length) throw _corrupt;
  return Uint8List.sublistView(out, 0, size);
}
