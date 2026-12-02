import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate/data/remote/credential_vault.dart';
import 'package:slate/data/remote/trusted_device_store.dart';
import 'package:slate/data/remote/webdav_config.dart';
import 'package:slate/data/storage/recent_files_store.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

void main() {
  group('CredentialVault', () {
    test('encrypts secrets without plaintext on disk and unlocks cleanly',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('slate_vault_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final vaultFile = File('${tempDir.path}${Platform.pathSeparator}vault.enc');
      final vault = CredentialVault(overrideFile: vaultFile, iterations: 1000);

      expect(await vault.hasVault(), isFalse);
      expect(await vault.readVaultId(), isNull);

      await vault.saveSecrets(
        passphrase: '2026',
        secrets: const <String, String>{
          'nas_1': 'super-secret-webdav-pass',
        },
      );

      expect(await vault.hasVault(), isTrue);
      final vaultId = await vault.readVaultId();
      expect(vaultId, isNotNull);
      expect(vaultId, isNotEmpty);

      final rawDisk = await vaultFile.readAsString();
      expect(rawDisk, isNot(contains('super-secret-webdav-pass')));
      expect(rawDisk, contains('aes-256-gcm'));

      // Preserves vault ID across updates.
      await vault.saveSecrets(
        passphrase: '2026',
        secrets: const <String, String>{
          'nas_1': 'updated-secret',
        },
      );
      expect(await vault.readVaultId(), vaultId);

      final unlocked = await vault.unlock(passphrase: '2026');
      expect(unlocked['nas_1'], 'updated-secret');

      await expectLater(
        vault.unlock(passphrase: 'wrong'),
        throwsA(isA<VaultUnlockException>()),
      );

      await vault.deleteVault();
      expect(await vault.hasVault(), isFalse);
    });
  });

  group('TrustedDeviceStore', () {
    test('encrypts passphrases per vaultId without plaintext on disk',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('slate_trust_store_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final trustFile =
          File('${tempDir.path}${Platform.pathSeparator}trusted_device.enc');
      final keyFile =
          File('${tempDir.path}${Platform.pathSeparator}.device_key');
      final store = TrustedDeviceStore(
        overrideTrustFile: trustFile,
        overrideKeyFile: keyFile,
      );

      expect(await store.isTrusted('vault_a'), isFalse);

      await store.savePassphrase(vaultId: 'vault_a', passphrase: 'pass-a');
      await store.savePassphrase(vaultId: 'vault_b', passphrase: 'pass-b');

      expect(await store.isTrusted('vault_a'), isTrue);
      expect(await store.loadPassphrase('vault_a'), 'pass-a');
      expect(await store.loadPassphrase('vault_b'), 'pass-b');

      final rawTrust = await trustFile.readAsString();
      expect(rawTrust, isNot(contains('pass-a')));
      expect(rawTrust, isNot(contains('pass-b')));

      await store.revokeTrust('vault_a');
      expect(await store.isTrusted('vault_a'), isFalse);
      expect(await store.loadPassphrase('vault_b'), 'pass-b');

      await store.revokeTrust('vault_b');
      expect(await trustFile.exists(), isFalse);
    });
  });

  group('WorkspaceController trusted device auto-unlock', () {
    Future<void> waitForAsyncInit() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }

    test('auto-unlocks on restart when current device is trusted', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('slate_workspace_trust_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final sep = Platform.pathSeparator;
      final stateFile = File('${tempDir.path}${sep}workspace_state.json');
      final endpointsFile = File('${tempDir.path}${sep}remote_endpoints.json');
      final vaultFile = File('${tempDir.path}${sep}vault.enc');
      final trustFile = File('${tempDir.path}${sep}trusted_device.enc');
      final keyFile = File('${tempDir.path}$sep.device_key');

      WorkspaceController createController() => WorkspaceController(
            recentFilesStore: RecentFilesStore(overrideFile: stateFile),
            webdavProfileStore: WebDavProfileStore(overrideFile: endpointsFile),
            credentialVault:
                CredentialVault(overrideFile: vaultFile, iterations: 1000),
            trustedDeviceStore: TrustedDeviceStore(
              overrideTrustFile: trustFile,
              overrideKeyFile: keyFile,
            ),
            enableAutoSaveTimer: false,
            loadPersistedState: true,
          );

      // Session 1: configure WebDAV profile, set passphrase, and trust device.
      final first = createController();
      await waitForAsyncInit();
      await first.saveWebdavProfile(
        const WebDavProfile(
          id: 'nas_1',
          name: 'Home NAS',
          baseUrl: 'https://nas.local/webdav',
          username: 'teacher',
          password: 'secret-password',
        ),
      );
      await first.setVaultPassphrase('1234');
      await first.setTrustCurrentDevice(true);
      expect(first.isCurrentDeviceTrusted, isTrue);
      expect(first.isVaultUnlocked, isTrue);
      first.dispose();

      // Session 2: restarts and auto-unlocks without passphrase prompt.
      final second = createController();
      await waitForAsyncInit();
      expect(second.hasCredentialVault, isTrue);
      expect(second.isCurrentDeviceTrusted, isTrue);
      expect(second.isVaultUnlocked, isTrue);
      expect(second.needsVaultUnlock, isFalse);
      expect(second.activeWebdavProfile?.password, 'secret-password');

      // Rotate passphrase while trusted -> trust stays in sync.
      await second.setVaultPassphrase('5678');
      second.dispose();

      // Session 3: still auto-unlocks with rotated passphrase.
      final third = createController();
      await waitForAsyncInit();
      expect(third.isCurrentDeviceTrusted, isTrue);
      expect(third.isVaultUnlocked, isTrue);
      expect(third.activeWebdavProfile?.password, 'secret-password');

      // Revoke trust on this device.
      await third.setTrustCurrentDevice(false);
      expect(third.isCurrentDeviceTrusted, isFalse);
      third.dispose();

      // Session 4: now requires manual unlock.
      final fourth = createController();
      await waitForAsyncInit();
      expect(fourth.hasCredentialVault, isTrue);
      expect(fourth.isCurrentDeviceTrusted, isFalse);
      expect(fourth.needsVaultUnlock, isTrue);
      expect(fourth.activeWebdavProfile?.password, isEmpty);

      // Unlocking with trustDevice: true restores auto-unlock in one step.
      await fourth.unlockVault('5678', trustDevice: true);
      expect(fourth.isCurrentDeviceTrusted, isTrue);
      expect(fourth.isVaultUnlocked, isTrue);
      expect(fourth.activeWebdavProfile?.password, 'secret-password');

      // Clearing vault also revokes device trust.
      await fourth.clearVault();
      expect(fourth.hasCredentialVault, isFalse);
      expect(fourth.isCurrentDeviceTrusted, isFalse);
      expect(await trustFile.exists(), isFalse);
      fourth.dispose();
    });

    test('clears stale trust and falls back to locked state if vault changed',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('slate_workspace_stale_trust');
      addTearDown(() => tempDir.delete(recursive: true));

      final sep = Platform.pathSeparator;
      final stateFile = File('${tempDir.path}${sep}workspace_state.json');
      final endpointsFile = File('${tempDir.path}${sep}remote_endpoints.json');
      final vaultFile = File('${tempDir.path}${sep}vault.enc');
      final trustFile = File('${tempDir.path}${sep}trusted_device.enc');
      final keyFile = File('${tempDir.path}$sep.device_key');

      final vault = CredentialVault(overrideFile: vaultFile, iterations: 1000);
      final trust = TrustedDeviceStore(
        overrideTrustFile: trustFile,
        overrideKeyFile: keyFile,
      );

      await vault.saveSecrets(
        passphrase: 'old-pass',
        secrets: const <String, String>{'nas_1': 'pw'},
      );
      final vaultId = (await vault.readVaultId())!;
      await trust.savePassphrase(vaultId: vaultId, passphrase: 'old-pass');

      // Simulate passphrase rotated on another device.
      await vault.saveSecrets(
        passphrase: 'new-pass',
        secrets: const <String, String>{'nas_1': 'pw'},
      );

      final controller = WorkspaceController(
        recentFilesStore: RecentFilesStore(overrideFile: stateFile),
        webdavProfileStore: WebDavProfileStore(overrideFile: endpointsFile),
        credentialVault: vault,
        trustedDeviceStore: trust,
        enableAutoSaveTimer: false,
        loadPersistedState: true,
      );
      await waitForAsyncInit();

      expect(controller.hasCredentialVault, isTrue);
      expect(controller.isCurrentDeviceTrusted, isFalse);
      expect(controller.needsVaultUnlock, isTrue);
      expect(await trust.isTrusted(vaultId), isFalse);
      controller.dispose();
    });
  });
}
