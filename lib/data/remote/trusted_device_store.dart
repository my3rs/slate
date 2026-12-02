import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../storage/slate_data_paths.dart';

/// Device-local encrypted store for auto-unlock passphrases on trusted devices.
///
/// Always persists inside the current machine's local user profile (`~/.slate/`
/// or `%APPDATA%\.slate`), never inside a portable `slate_data/` folder.
/// This ensures trusting a personal computer does not weaken security when
/// carrying a Portable Mode USB drive to a public/classroom machine.
class TrustedDeviceStore {
  TrustedDeviceStore({
    this.overrideTrustFile,
    this.overrideKeyFile,
  });

  final File? overrideTrustFile;
  final File? overrideKeyFile;

  static final AesGcm _cipher = AesGcm.with256bits();
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final Random _secureRandom = Random.secure();

  File? _resolveTrustFile() {
    return overrideTrustFile ?? SlateDataPaths.instance.trustedDeviceVaultFile;
  }

  File? _resolveKeyFile() {
    return overrideKeyFile ?? SlateDataPaths.instance.localDeviceKeyFile;
  }

  Future<bool> isTrusted(String vaultId) async {
    final passphrase = await loadPassphrase(vaultId);
    return passphrase != null && passphrase.isNotEmpty;
  }

  /// Loads the saved unlock passphrase for [vaultId] on this device, or `null`
  /// if this device is not trusted or the stored data cannot be verified.
  Future<String?> loadPassphrase(String vaultId) async {
    if (vaultId.isEmpty) return null;
    final entries = await _readEntries();
    final value = entries[vaultId];
    return (value != null && value.isNotEmpty) ? value : null;
  }

  /// Saves [passphrase] for [vaultId] in this device's local encrypted store.
  Future<void> savePassphrase({
    required String vaultId,
    required String passphrase,
  }) async {
    if (vaultId.isEmpty || passphrase.isEmpty) return;
    final trustFile = _resolveTrustFile();
    final keyFile = _resolveKeyFile();
    if (trustFile == null || keyFile == null) {
      throw StateError('无法定位本机安全存储目录');
    }

    final entries = await _readEntries();
    entries[vaultId] = passphrase;
    await _writeEntries(
      trustFile: trustFile,
      keyFile: keyFile,
      entries: entries,
    );
  }

  /// Removes any saved passphrase for [vaultId] on this device.
  Future<void> revokeTrust(String vaultId) async {
    if (vaultId.isEmpty) return;
    final trustFile = _resolveTrustFile();
    final keyFile = _resolveKeyFile();
    if (trustFile == null || !await trustFile.exists()) return;

    final entries = await _readEntries();
    if (!entries.containsKey(vaultId)) return;
    entries.remove(vaultId);

    if (entries.isEmpty) {
      await trustFile.delete();
      return;
    }
    if (keyFile == null) return;
    await _writeEntries(
      trustFile: trustFile,
      keyFile: keyFile,
      entries: entries,
    );
  }

  Future<Map<String, String>> _readEntries() async {
    final trustFile = _resolveTrustFile();
    final keyFile = _resolveKeyFile();
    if (trustFile == null ||
        keyFile == null ||
        !await trustFile.exists() ||
        !await keyFile.exists()) {
      return <String, String>{};
    }

    try {
      final raw = await trustFile.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return <String, String>{};
      }

      final salt = base64Decode(decoded['salt'] as String);
      final nonce = base64Decode(decoded['nonce'] as String);
      final cipherText = base64Decode(decoded['ct'] as String);
      final macBytes = base64Decode(decoded['mac'] as String);

      final key = await _deriveDeviceKey(
        keyFile: keyFile,
        salt: salt,
        createIfMissing: false,
      );
      if (key == null) return <String, String>{};

      final clearBytes = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
      );
      final payload = jsonDecode(utf8.decode(clearBytes));
      if (payload is! Map<String, dynamic>) {
        return <String, String>{};
      }
      return payload.map(
        (k, v) => MapEntry<String, String>(k, v?.toString() ?? ''),
      );
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> _writeEntries({
    required File trustFile,
    required File keyFile,
    required Map<String, String> entries,
  }) async {
    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveDeviceKey(
      keyFile: keyFile,
      salt: salt,
      createIfMissing: true,
    );
    if (key == null) {
      throw StateError('无法初始化本机设备密钥');
    }

    final plaintext = utf8.encode(jsonEncode(entries));
    final secretBox = await _cipher.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
    );

    final envelope = const JsonEncoder.withIndent('  ').convert(
      <String, dynamic>{
        'v': 1,
        'alg': 'aes-256-gcm',
        'kdf': 'hkdf-sha256',
        'salt': base64Encode(salt),
        'nonce': base64Encode(secretBox.nonce),
        'ct': base64Encode(secretBox.cipherText),
        'mac': base64Encode(secretBox.mac.bytes),
      },
    );

    await trustFile.parent.create(recursive: true);
    final tmp = File('${trustFile.path}.tmp');
    await tmp.writeAsString(envelope, encoding: utf8, flush: true);
    if (await trustFile.exists()) {
      await trustFile.delete();
    }
    await tmp.rename(trustFile.path);
    await _restrictPermissionsBestEffort(trustFile);
  }

  Future<SecretKey?> _deriveDeviceKey({
    required File keyFile,
    required List<int> salt,
    required bool createIfMissing,
  }) async {
    List<int> rawSecret;
    if (await keyFile.exists()) {
      final rawText = (await keyFile.readAsString(encoding: utf8)).trim();
      if (rawText.isEmpty) return null;
      rawSecret = base64Decode(rawText);
    } else if (createIfMissing) {
      rawSecret = _randomBytes(32);
      await keyFile.parent.create(recursive: true);
      final tmp = File('${keyFile.path}.tmp');
      await tmp.writeAsString(
        base64Encode(rawSecret),
        encoding: utf8,
        flush: true,
      );
      await tmp.rename(keyFile.path);
      await _restrictPermissionsBestEffort(keyFile);
    } else {
      return null;
    }

    final info = utf8.encode(
      'slate-trusted-device:${Platform.operatingSystem}:${keyFile.parent.path}',
    );
    return _hkdf.deriveKey(
      secretKey: SecretKey(rawSecret),
      nonce: salt,
      info: info,
    );
  }

  Future<void> _restrictPermissionsBestEffort(File file) async {
    if (Platform.isWindows) return;
    try {
      await Process.run('chmod', <String>['600', file.path]);
    } catch (_) {
      // Best-effort POSIX permission hardening.
    }
  }

  List<int> _randomBytes(int length) {
    return List<int>.generate(
      length,
      (_) => _secureRandom.nextInt(256),
      growable: false,
    );
  }
}
