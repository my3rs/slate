import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:super_clipboard/super_clipboard.dart';

/// Raw image data read from the system clipboard.
class ClipboardImageData {
  const ClipboardImageData({
    required this.bytes,
    required this.filename,
  });

  final Uint8List bytes;
  final String filename;
}

/// Cross-platform reader for image payloads in the system clipboard
/// (screenshots, copied web images, and copied local image files on macOS/Windows).
class ClipboardImageService {
  const ClipboardImageService._();

  static const List<({FileFormat format, String ext})> _imageFormats =
      <({FileFormat format, String ext})>[
    (format: Formats.png, ext: 'png'),
    (format: Formats.jpeg, ext: 'jpg'),
    (format: Formats.webp, ext: 'webp'),
    (format: Formats.gif, ext: 'gif'),
    (format: Formats.bmp, ext: 'bmp'),
  ];

  static const Set<String> _supportedFileExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  };

  /// Reads all available images from the system clipboard.
  /// Returns an empty list if the clipboard has no image or clipboard access is
  /// unavailable (for example in widget tests).
  static Future<List<ClipboardImageData>> readImages() async {
    try {
      final clipboard = SystemClipboard.instance;
      if (clipboard == null) return const <ClipboardImageData>[];

      final reader = await clipboard.read();
      final results = <ClipboardImageData>[];
      int index = 0;

      for (final item in reader.items) {
        final image = await _readItemImage(item, ++index);
        if (image != null) {
          results.add(image);
        }
      }
      return results;
    } on MissingPluginException {
      return const <ClipboardImageData>[];
    } on UnsupportedError {
      return const <ClipboardImageData>[];
    } catch (e) {
      debugPrint('ClipboardImageService.readImages failed: $e');
      return const <ClipboardImageData>[];
    }
  }

  static Future<ClipboardImageData?> _readItemImage(
    ClipboardDataReader item,
    int index,
  ) async {
    for (final entry in _imageFormats) {
      if (!item.canProvide(entry.format)) continue;
      final data = await _readFileFormat(item, entry.format, entry.ext, index);
      if (data != null && data.bytes.isNotEmpty) {
        return data;
      }
    }

    // Fallback: local file URI pointing to a supported image file.
    if (item.canProvide(Formats.fileUri)) {
      final uri = await item.readValue(Formats.fileUri);
      if (uri != null && uri.scheme == 'file') {
        try {
          final file = File.fromUri(uri);
          final name = file.path.split(RegExp(r'[\\/]')).last;
          final dot = name.lastIndexOf('.');
          final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
          if (_supportedFileExtensions.contains(ext) && await file.exists()) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) {
              return ClipboardImageData(bytes: bytes, filename: name);
            }
          }
        } catch (e) {
          debugPrint('ClipboardImageService: failed to read file URI: $e');
        }
      }
    }

    return null;
  }

  static Future<ClipboardImageData?> _readFileFormat(
    ClipboardDataReader item,
    FileFormat format,
    String fallbackExt,
    int index,
  ) async {
    final completer = Completer<ClipboardImageData?>();
    final progress = item.getFile(
      format,
      (file) async {
        try {
          final bytes = await file.readAll();
          final rawName = file.fileName?.trim();
          final filename = (rawName != null && rawName.isNotEmpty)
              ? rawName
              : 'pasted_image_$index.$fallbackExt';
          if (!completer.isCompleted) {
            completer.complete(
              bytes.isEmpty
                  ? null
                  : ClipboardImageData(bytes: bytes, filename: filename),
            );
          }
        } catch (e) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        }
      },
      onError: (_) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );

    if (progress == null) return null;
    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
  }
}
