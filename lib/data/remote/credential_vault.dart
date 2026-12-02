import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../storage/slate_data_paths.dart';

class VaultUnlockException implements Exception {
  const VaultUnlockException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Encrypted credential vault (`vault.enc`) using PBKDF2-HMAC-SHA256 key
/// derivation + AES-256-GCM authenticated encryption.
/// Never writes plaintext secrets to disk; works identically in Portable Mode
/// (`slate_data/vault.enc`) and Standard Mode (`~/.slate/vault.enc`).
class CredentialVault {
  CredentialVault({
    this.overrideFile,
    this.iterations = 100000,
  });

  final File? overrideFile;
  final int iterations;

  static final AesGcm _cipher = AesGcm.with256bits();
  static final Random _secureRandom = Random.secure();

  File? _resolveFile() {
    return overrideFile ?? SlateDataPaths.instance.credentialVaultFile;
  }

  Future<bool> hasVault() async {
    final file = _resolveFile();
    return file != null && await file.exists();
  }

  /// Reads the stable vault identifier stored in `vault.enc` metadata.
  /// For legacy `vault.enc` files written before `id` existed, falls back to
  /// a deterministic path-based key until the next save assigns a random ID.
  Future<String?> readVaultId() async {
    final file = _resolveFile();
    if (file == null || !await file.exists()) {
      return null;
    }
    try {
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final id = decoded['id'];
        if (id is String && id.trim().isNotEmpty) {
          return id.trim();
        }
      }
    } catch (_) {
      // Fall back to path-derived key if metadata cannot be parsed.
    }
    return 'legacy:${file.path}';
  }

  /// Encrypts [secrets] (`profileId -> secret`) with [passphrase] and writes
  /// atomically to `vault.enc`.
  Future<void> saveSecrets({
    required String passphrase,
    required Map<String, String> secrets,
  }) async {
    if (passphrase.isEmpty) {
      throw const VaultUnlockException('解锁口令不能为空');
    }
    final file = _resolveFile();
    if (file == null) {
      throw const VaultUnlockException('无法定位数据目录');
    }

    final existingId = await _readExplicitVaultId(file);
    final vaultId = existingId ?? _randomHex(16);

    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(
      passphrase: passphrase,
      salt: salt,
      iterations: iterations,
    );

    final plaintext = utf8.encode(jsonEncode(secrets));
    final secretBox = await _cipher.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
    );

    final envelope = const JsonEncoder.withIndent('  ').convert(
      <String, dynamic>{
        'v': 1,
        'id': vaultId,
        'kdf': 'pbkdf2-hmac-sha256',
        'iter': iterations,
        'alg': 'aes-256-gcm',
        'salt': base64Encode(salt),
        'nonce': base64Encode(secretBox.nonce),
        'ct': base64Encode(secretBox.cipherText),
        'mac': base64Encode(secretBox.mac.bytes),
      },
    );

    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(envelope, encoding: utf8, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  /// Decrypts `vault.enc` using [passphrase] and returns the stored secret map.
  /// Throws [VaultUnlockException] if the passphrase is wrong or data is corrupt.
  Future<Map<String, String>> unlock({required String passphrase}) async {
    if (passphrase.isEmpty) {
      throw const VaultUnlockException('请输入解锁口令');
    }
    final file = _resolveFile();
    if (file == null || !await file.exists()) {
      return const <String, String>{};
    }

    try {
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const VaultUnlockException('凭据文件格式损坏');
      }

      final iter = (decoded['iter'] as num?)?.toInt() ?? iterations;
      final salt = base64Decode(decoded['salt'] as String);
      final nonce = base64Decode(decoded['nonce'] as String);
      final cipherText = base64Decode(decoded['ct'] as String);
      final macBytes = base64Decode(decoded['mac'] as String);

      final key = await _deriveKey(
        passphrase: passphrase,
        salt: salt,
        iterations: iter,
      );

      final clearBytes = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
      );

      final secretMap = jsonDecode(utf8.decode(clearBytes));
      if (secretMap is! Map<String, dynamic>) {
        throw const VaultUnlockException('凭据内容格式无效');
      }
      return secretMap.map(
        (k, v) => MapEntry<String, String>(k, v?.toString() ?? ''),
      );
    } on SecretBoxAuthenticationError {
      throw const VaultUnlockException('解锁口令不正确');
    } on VaultUnlockException {
      rethrow;
    } catch (_) {
      throw const VaultUnlockException('无法解密凭据文件，请确认口令是否正确');
    }
  }

  Future<void> deleteVault() async {
    final file = _resolveFile();
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  Future<SecretKey> _deriveKey({
    required String passphrase,
    required List<int> salt,
    required int iterations,
  }) {
    final pbkdf2 = Pbkdf2.hmacSha256(
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  Future<String?> _readExplicitVaultId(File file) async {
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final id = decoded['id'];
        if (id is String && id.trim().isNotEmpty) {
          return id.trim();
        }
      }
    } catch (_) {
      // Ignore corrupt or legacy metadata and assign a fresh ID.
    }
    return null;
  }

  List<int> _randomBytes(int length) {
    return List<int>.generate(
      length,
      (_) => _secureRandom.nextInt(256),
      growable: false,
    );
  }

  String _randomHex(int byteLength) {
    final bytes = _randomBytes(byteLength);
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
