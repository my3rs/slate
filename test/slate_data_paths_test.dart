import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate/data/storage/slate_data_paths.dart';

void main() {
  group('SlateDataPaths', () {
    test('resolves macOS .app bundle executable to outer directory', () {
      final outer = SlateDataPaths.resolveAppOuterDirectory(
        executablePath: '/Volumes/ClassUSB/Slate.app/Contents/MacOS/slate',
      );
      expect(outer, '/Volumes/ClassUSB');
    });

    test('resolves Windows executable to its containing directory', () {
      final outer = SlateDataPaths.resolveAppOuterDirectory(
        executablePath: r'E:\Slate\slate.exe',
      );
      expect(outer, r'E:\Slate');
    });

    test('defaults to standard home directory when slate_data is absent',
        () async {
      final tempAppDir = await Directory.systemTemp.createTemp('slate_app_std');
      final tempHomeDir =
          await Directory.systemTemp.createTemp('slate_home_std');
      addTearDown(() async {
        await tempAppDir.delete(recursive: true);
        await tempHomeDir.delete(recursive: true);
      });

      final paths = SlateDataPaths(
        overrideExecutablePath:
            '${tempAppDir.path}${Platform.pathSeparator}slate',
        overrideHomeDir: tempHomeDir.path,
      );

      expect(paths.isPortableMode, isFalse);
      expect(
        paths.activeDataDirPath,
        '${tempHomeDir.path}${Platform.pathSeparator}.slate',
      );
    });

    test('activates portable mode automatically when slate_data exists',
        () async {
      final tempAppDir =
          await Directory.systemTemp.createTemp('slate_app_port');
      final tempHomeDir =
          await Directory.systemTemp.createTemp('slate_home_port');
      addTearDown(() async {
        await tempAppDir.delete(recursive: true);
        await tempHomeDir.delete(recursive: true);
      });

      final portableDir = Directory(
        '${tempAppDir.path}${Platform.pathSeparator}${SlateDataPaths.portableFolderName}',
      );
      await portableDir.create();

      final paths = SlateDataPaths(
        overrideExecutablePath:
            '${tempAppDir.path}${Platform.pathSeparator}slate',
        overrideHomeDir: tempHomeDir.path,
      );

      expect(paths.isPortableMode, isTrue);
      expect(paths.activeDataDirPath, portableDir.path);
      expect(
        paths.trustedDeviceVaultFile?.path,
        '${tempHomeDir.path}${Platform.pathSeparator}.slate${Platform.pathSeparator}trusted_device.enc',
      );
      expect(
        paths.localDeviceKeyFile?.path,
        '${tempHomeDir.path}${Platform.pathSeparator}.slate${Platform.pathSeparator}.device_key',
      );
    });

    test('initializePortableDirectory creates slate_data and switches mode',
        () async {
      final tempAppDir =
          await Directory.systemTemp.createTemp('slate_app_init');
      final tempHomeDir =
          await Directory.systemTemp.createTemp('slate_home_init');
      addTearDown(() async {
        await tempAppDir.delete(recursive: true);
        await tempHomeDir.delete(recursive: true);
      });

      final paths = SlateDataPaths(
        overrideExecutablePath:
            '${tempAppDir.path}${Platform.pathSeparator}slate',
        overrideHomeDir: tempHomeDir.path,
      );
      expect(paths.isPortableMode, isFalse);

      final created = await paths.initializePortableDirectory();
      expect(await created.exists(), isTrue);
      expect(paths.isPortableMode, isTrue);
      expect(paths.activeDataDirPath, created.path);
      expect(paths.needsFirstRunModeChoice, isFalse);
    });

    test('needsFirstRunModeChoice is true only before any mode is initialized',
        () async {
      final tempAppDir =
          await Directory.systemTemp.createTemp('slate_app_first');
      final tempHomeDir =
          await Directory.systemTemp.createTemp('slate_home_first');
      addTearDown(() async {
        await tempAppDir.delete(recursive: true);
        await tempHomeDir.delete(recursive: true);
      });

      final paths = SlateDataPaths(
        overrideExecutablePath:
            '${tempAppDir.path}${Platform.pathSeparator}slate',
        overrideHomeDir: tempHomeDir.path,
      );
      expect(paths.needsFirstRunModeChoice, isTrue);

      final stateFile = paths.workspaceStateFile!;
      await stateFile.parent.create(recursive: true);
      await stateFile.writeAsString('{}');
      expect(paths.needsFirstRunModeChoice, isFalse);
    });
  });
}
