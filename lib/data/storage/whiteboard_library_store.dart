import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:markdraw/markdraw.dart';

import 'slate_data_paths.dart';

/// Persistent, workspace-wide store for whiteboard library items
/// (`.excalidrawlib` / `.markdrawlib`).
///
/// Shared across all open whiteboard tabs and stored at
/// `<activeDataDir>/whiteboard_library.excalidrawlib` so both Standard Mode and
/// Portable Mode carry the user's reusable diagram templates automatically.
class WhiteboardLibraryStore extends ChangeNotifier {
  WhiteboardLibraryStore({
    File? Function()? storageFileResolver,
  }) : _storageFileResolver = storageFileResolver;

  final File? Function()? _storageFileResolver;
  List<LibraryItem> _items = const <LibraryItem>[];
  bool _loaded = false;

  /// Unmodifiable snapshot of all library items in display order.
  List<LibraryItem> get items => List<LibraryItem>.unmodifiable(_items);

  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  int get length => _items.length;
  bool get isLoaded => _loaded;

  File? get _storageFile => _storageFileResolver != null
      ? _storageFileResolver()
      : SlateDataPaths.instance.whiteboardLibraryFile;

  /// Loads persisted library items from disk if present.
  Future<void> load() async {
    _loaded = true;
    final file = _storageFile;
    if (file == null || !await file.exists()) {
      return;
    }
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final parsed = ExcalidrawLibCodec.parse(raw);
      final normalized = _normalizeIncomingItems(
        parsed.value.items,
        existingIds: <String>{},
        startingIndex: 1,
      );
      _items = normalized;
      notifyListeners();
    } catch (e) {
      debugPrint('WhiteboardLibraryStore: failed to load library: $e');
    }
  }

  /// Creates a new [LibraryItem] from the selected whiteboard elements and
  /// appends it to the library.
  Future<LibraryItem?> addFromElements({
    required List<Element> elements,
    String? name,
    List<Element> allSceneElements = const <Element>[],
    Map<String, ImageFile> sceneFiles = const <String, ImageFile>{},
  }) async {
    if (elements.isEmpty) return null;
    final resolvedName = _resolveName(name, fallbackIndex: _items.length + 1);
    final item = LibraryUtils.createFromElements(
      elements: elements,
      name: resolvedName,
      allSceneElements: allSceneElements,
      sceneFiles: sceneFiles,
    );
    _items = <LibraryItem>[..._items, item];
    notifyListeners();
    await _persist();
    return item;
  }

  /// Imports library items from `.excalidrawlib`, `.markdrawlib`, or `.json`
  /// file content and appends them to the store.
  ///
  /// Returns the number of valid items imported.
  Future<int> importFromContent(String content, String fileName) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return 0;

    final lower = fileName.trim().toLowerCase();
    ParseResult<LibraryDocument> parsed;
    if (lower.endsWith('.markdrawlib')) {
      parsed = LibraryCodec.parse(trimmed);
    } else if (lower.endsWith('.excalidrawlib')) {
      parsed = ExcalidrawLibCodec.parse(trimmed);
    } else {
      // Auto-detect for `.json` or custom extensions
      parsed = ExcalidrawLibCodec.parse(trimmed);
      if (parsed.value.items.isEmpty) {
        final fallback = LibraryCodec.parse(trimmed);
        if (fallback.value.items.isNotEmpty) {
          parsed = fallback;
        }
      }
    }

    final existingIds = _items.map((item) => item.id).toSet();
    final incoming = _normalizeIncomingItems(
      parsed.value.items,
      existingIds: existingIds,
      startingIndex: _items.length + 1,
    );
    if (incoming.isEmpty) return 0;

    _items = <LibraryItem>[..._items, ...incoming];
    notifyListeners();
    await _persist();
    return incoming.length;
  }

  /// Serializes either all items or only those matching [itemIds].
  String exportContent({
    Set<String>? itemIds,
    DocumentFormat format = DocumentFormat.excalidrawLibrary,
  }) {
    final targetItems = itemIds == null
        ? _items
        : _items.where((item) => itemIds.contains(item.id)).toList();
    final doc = LibraryDocument(items: targetItems);
    return switch (format) {
      DocumentFormat.markdrawLibrary => LibraryCodec.serialize(doc),
      _ => ExcalidrawLibCodec.serialize(doc),
    };
  }

  /// Renames the library item matching [id]. Returns true if updated.
  Future<bool> renameItem(String id, String newName) async {
    final cleaned = newName.trim();
    if (cleaned.isEmpty) return false;
    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return false;
    if (_items[index].name == cleaned) return false;

    final next = List<LibraryItem>.of(_items);
    next[index] = next[index].copyWith(name: cleaned);
    _items = next;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Duplicates the library item matching [id] right after the original.
  Future<LibraryItem?> duplicateItem(String id) async {
    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return null;
    final source = _items[index];
    final copy = source.copyWith(
      id: ElementId.generate().value,
      name: '${source.name} 副本',
      created: DateTime.now().millisecondsSinceEpoch,
    );
    final next = List<LibraryItem>.of(_items)..insert(index + 1, copy);
    _items = next;
    notifyListeners();
    await _persist();
    return copy;
  }

  /// Removes a single item by [id]. Returns true if removed.
  Future<bool> removeItem(String id) async {
    final removed = await removeItems(<String>[id]);
    return removed > 0;
  }

  /// Removes all items whose IDs are in [ids]. Returns count removed.
  Future<int> removeItems(Iterable<String> ids) async {
    final idSet = ids.toSet();
    if (idSet.isEmpty) return 0;
    final before = _items.length;
    final next = _items.where((item) => !idSet.contains(item.id)).toList();
    final removedCount = before - next.length;
    if (removedCount == 0) return 0;

    _items = next;
    notifyListeners();
    await _persist();
    return removedCount;
  }

  /// Clears all items from the library.
  Future<int> clearAll() async {
    if (_items.isEmpty) return 0;
    final removedCount = _items.length;
    _items = const <LibraryItem>[];
    notifyListeners();
    await _persist();
    return removedCount;
  }

  /// Moves an item from [oldIndex] to [newIndex] (0-based destination index).
  Future<bool> moveItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= _items.length ||
        newIndex < 0 ||
        newIndex >= _items.length ||
        oldIndex == newIndex) {
      return false;
    }
    final next = List<LibraryItem>.of(_items);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    _items = next;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Returns items whose name matches [query] (case-insensitive).
  List<LibraryItem> search(String query) {
    final cleaned = query.trim().toLowerCase();
    if (cleaned.isEmpty) return items;
    return List<LibraryItem>.unmodifiable(
      _items.where((item) => item.name.toLowerCase().contains(cleaned)),
    );
  }

  static List<LibraryItem> _normalizeIncomingItems(
    List<LibraryItem> rawItems, {
    required Set<String> existingIds,
    required int startingIndex,
  }) {
    final normalized = <LibraryItem>[];
    var counter = startingIndex;

    for (final item in rawItems) {
      if (item.elements.isEmpty) continue;
      var id = item.id.trim();
      if (id.isEmpty || existingIds.contains(id)) {
        id = ElementId.generate().value;
      }
      existingIds.add(id);

      final name = _resolveName(item.name, fallbackIndex: counter);
      counter++;

      normalized.add(
        item.copyWith(
          id: id,
          name: name,
          created: item.created > 0
              ? item.created
              : DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    return normalized;
  }

  static String _resolveName(String? raw, {required int fallbackIndex}) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? '素材 $fallbackIndex' : trimmed;
  }

  Future<void> _persist() async {
    final file = _storageFile;
    if (file == null) return;
    try {
      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final serialized = exportContent(format: DocumentFormat.excalidrawLibrary);
      final tmp = File(
        '${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
      );
      await tmp.writeAsString(serialized);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('WhiteboardLibraryStore: failed to persist library: $e');
    }
  }
}
