import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:markdraw/markdraw.dart';

import 'slate_data_paths.dart';

/// A named group of whiteboard library items displayed as a section in the
/// library panel.
class WhiteboardLibraryGroup {
  const WhiteboardLibraryGroup({
    required this.name,
    required this.items,
  });

  final String name;
  final List<LibraryItem> items;
}

/// Summary returned by [WhiteboardLibraryStore.importFromContent].
class LibraryImportResult {
  const LibraryImportResult({
    required this.groupName,
    required this.importedCount,
    required this.skippedCount,
  });

  final String groupName;
  final int importedCount;
  final int skippedCount;

  int get totalValidCount => importedCount + skippedCount;
}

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

  static const String defaultGroupName = '默认分组';
  static const String _metaRootKey = 'slateMeta';

  final File? Function()? _storageFileResolver;
  List<LibraryItem> _items = const <LibraryItem>[];
  Map<String, String> _itemGroups = <String, String>{};
  List<String> _groupOrder = <String>[];
  bool _loaded = false;

  /// Unmodifiable snapshot of all library items in display order.
  List<LibraryItem> get items => List<LibraryItem>.unmodifiable(_items);

  /// Unmodifiable snapshot of active group names in display order.
  List<String> get groupNames => List<String>.unmodifiable(_groupOrder);

  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  int get length => _items.length;
  bool get isLoaded => _loaded;

  File? get _storageFile => _storageFileResolver != null
      ? _storageFileResolver()
      : SlateDataPaths.instance.whiteboardLibraryFile;

  /// Returns the group name assigned to [itemId], defaulting to
  /// [defaultGroupName].
  String groupOf(String itemId) {
    final name = _itemGroups[itemId]?.trim();
    return (name == null || name.isEmpty) ? defaultGroupName : name;
  }

  /// Derives a clean group name from an imported library filename by stripping
  /// directory segments and known library file extensions.
  static String groupNameFromFileName(String fileName) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return defaultGroupName;
    final baseName = trimmed.split(RegExp(r'[\\/]')).last.trim();
    if (baseName.isEmpty) return defaultGroupName;
    final stripped = baseName
        .replaceFirst(
          RegExp(r'\.(excalidrawlib|markdrawlib|json)$', caseSensitive: false),
          '',
        )
        .trim();
    return stripped.isEmpty ? defaultGroupName : stripped;
  }

  /// Loads persisted library items and group metadata from disk if present.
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
      final normalized = _normalizeLoadedItems(
        parsed.value.items,
        startingIndex: 1,
      );

      final loadedItemGroups = <String, String>{};
      final loadedGroupOrder = <String>[];
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final meta = decoded[_metaRootKey];
          if (meta is Map<String, dynamic>) {
            final rawItemGroups = meta['itemGroups'];
            if (rawItemGroups is Map) {
              for (final entry in rawItemGroups.entries) {
                final key = entry.key?.toString().trim() ?? '';
                final value = entry.value?.toString().trim() ?? '';
                if (key.isNotEmpty && value.isNotEmpty) {
                  loadedItemGroups[key] = value;
                }
              }
            }
            final rawGroupOrder = meta['groupOrder'];
            if (rawGroupOrder is List) {
              for (final entry in rawGroupOrder) {
                final name = entry?.toString().trim() ?? '';
                if (name.isNotEmpty && !loadedGroupOrder.contains(name)) {
                  loadedGroupOrder.add(name);
                }
              }
            }
          }
        }
      } catch (_) {
        // Ignore malformed side metadata; items still load cleanly into default group.
      }

      _items = normalized;
      _itemGroups = <String, String>{
        for (final item in _items)
          item.id: loadedItemGroups[item.id] ?? defaultGroupName,
      };
      _groupOrder = loadedGroupOrder;
      _syncGroupOrder();
      notifyListeners();
    } catch (e) {
      debugPrint('WhiteboardLibraryStore: failed to load library: $e');
    }
  }

  /// Creates a new [LibraryItem] from the selected whiteboard elements and
  /// appends it to the library (under [groupName] or [defaultGroupName]).
  Future<LibraryItem?> addFromElements({
    required List<Element> elements,
    String? name,
    String? groupName,
    List<Element> allSceneElements = const <Element>[],
    Map<String, ImageFile> sceneFiles = const <String, ImageFile>{},
  }) async {
    if (elements.isEmpty) return null;
    final resolvedName = _resolveName(name, fallbackIndex: _items.length + 1);
    final resolvedGroup = _resolveGroupName(groupName);
    final item = LibraryUtils.createFromElements(
      elements: elements,
      name: resolvedName,
      allSceneElements: allSceneElements,
      sceneFiles: sceneFiles,
    );
    _items = <LibraryItem>[..._items, item];
    _itemGroups = <String, String>{..._itemGroups, item.id: resolvedGroup};
    _ensureGroupInOrder(resolvedGroup);
    notifyListeners();
    await _persist();
    return item;
  }

  /// Imports library items from `.excalidrawlib`, `.markdrawlib`, or `.json`
  /// file content, deduplicating by item ID and grouping newly imported items
  /// under the file's name (without extension).
  Future<LibraryImportResult> importFromContent(
    String content,
    String fileName,
  ) async {
    final groupName = groupNameFromFileName(fileName);
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return LibraryImportResult(
        groupName: groupName,
        importedCount: 0,
        skippedCount: 0,
      );
    }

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
    final incoming = <LibraryItem>[];
    var skippedCount = 0;
    var counter = _items.length + 1;

    for (final item in parsed.value.items) {
      if (item.elements.isEmpty) continue;
      var id = item.id.trim();
      if (id.isEmpty) {
        id = ElementId.generate().value;
      } else if (existingIds.contains(id)) {
        skippedCount++;
        continue;
      }
      existingIds.add(id);

      final name = _resolveName(item.name, fallbackIndex: counter);
      counter++;

      incoming.add(
        item.copyWith(
          id: id,
          name: name,
          created: item.created > 0
              ? item.created
              : DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    if (incoming.isEmpty) {
      return LibraryImportResult(
        groupName: groupName,
        importedCount: 0,
        skippedCount: skippedCount,
      );
    }

    _items = <LibraryItem>[..._items, ...incoming];
    final nextGroups = Map<String, String>.of(_itemGroups);
    for (final item in incoming) {
      nextGroups[item.id] = groupName;
    }
    _itemGroups = nextGroups;
    _ensureGroupInOrder(groupName);
    notifyListeners();
    await _persist();
    return LibraryImportResult(
      groupName: groupName,
      importedCount: incoming.length,
      skippedCount: skippedCount,
    );
  }

  /// Serializes either all items or only those matching [itemIds] to pure
  /// standard `.excalidrawlib` / `.markdrawlib` format (without Slate-internal
  /// group metadata).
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

  /// Renames [oldName] to [newName]. If [newName] already exists, merges items
  /// into the existing group. Returns true if updated.
  Future<bool> renameGroup(String oldName, String newName) async {
    final cleanedOld = oldName.trim();
    final cleanedNew = newName.trim();
    if (cleanedOld.isEmpty || cleanedNew.isEmpty || cleanedOld == cleanedNew) {
      return false;
    }

    var changed = false;
    final nextGroups = Map<String, String>.of(_itemGroups);
    for (final item in _items) {
      if (groupOf(item.id) == cleanedOld) {
        nextGroups[item.id] = cleanedNew;
        changed = true;
      }
    }
    if (!changed) return false;

    _itemGroups = nextGroups;
    final nextOrder = <String>[];
    for (final name in _groupOrder) {
      final mapped = name == cleanedOld ? cleanedNew : name;
      if (!nextOrder.contains(mapped)) {
        nextOrder.add(mapped);
      }
    }
    _groupOrder = nextOrder;
    _syncGroupOrder();
    notifyListeners();
    await _persist();
    return true;
  }

  /// Removes all items belonging to [groupName]. Returns the number of items
  /// removed.
  Future<int> removeGroup(String groupName) async {
    final cleaned = groupName.trim();
    if (cleaned.isEmpty) return 0;
    final ids = _items
        .where((item) => groupOf(item.id) == cleaned)
        .map((item) => item.id)
        .toList();
    if (ids.isEmpty) return 0;
    return removeItems(ids);
  }

  /// Duplicates the library item matching [id] right after the original,
  /// keeping it in the same group.
  Future<LibraryItem?> duplicateItem(String id) async {
    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return null;
    final source = _items[index];
    final sourceGroup = groupOf(source.id);
    final copy = source.copyWith(
      id: ElementId.generate().value,
      name: '${source.name} 副本',
      created: DateTime.now().millisecondsSinceEpoch,
    );
    final next = List<LibraryItem>.of(_items)..insert(index + 1, copy);
    _items = next;
    _itemGroups = <String, String>{..._itemGroups, copy.id: sourceGroup};
    _ensureGroupInOrder(sourceGroup);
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
    final nextGroups = Map<String, String>.of(_itemGroups)
      ..removeWhere((key, _) => idSet.contains(key));
    _itemGroups = nextGroups;
    _syncGroupOrder();
    notifyListeners();
    await _persist();
    return removedCount;
  }

  /// Clears all items and groups from the library.
  Future<int> clearAll() async {
    if (_items.isEmpty) return 0;
    final removedCount = _items.length;
    _items = const <LibraryItem>[];
    _itemGroups = <String, String>{};
    _groupOrder = <String>[];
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

  /// Returns items whose name or group name matches [query] (case-insensitive).
  List<LibraryItem> search(String query) {
    final cleaned = query.trim().toLowerCase();
    if (cleaned.isEmpty) return items;
    return List<LibraryItem>.unmodifiable(
      _items.where(
        (item) =>
            item.name.toLowerCase().contains(cleaned) ||
            groupOf(item.id).toLowerCase().contains(cleaned),
      ),
    );
  }

  /// Returns non-empty [WhiteboardLibraryGroup] sections in display order,
  /// optionally filtered by [query] (matching item name or group name).
  List<WhiteboardLibraryGroup> groupedItems({String query = ''}) {
    final cleaned = query.trim().toLowerCase();
    final buckets = <String, List<LibraryItem>>{};
    for (final item in _items) {
      final groupName = groupOf(item.id);
      if (cleaned.isNotEmpty) {
        final matchesItem = item.name.toLowerCase().contains(cleaned);
        final matchesGroup = groupName.toLowerCase().contains(cleaned);
        if (!matchesItem && !matchesGroup) continue;
      }
      buckets.putIfAbsent(groupName, () => <LibraryItem>[]).add(item);
    }

    final result = <WhiteboardLibraryGroup>[];
    for (final name in _groupOrder) {
      final groupItems = buckets.remove(name);
      if (groupItems != null && groupItems.isNotEmpty) {
        result.add(
          WhiteboardLibraryGroup(
            name: name,
            items: List<LibraryItem>.unmodifiable(groupItems),
          ),
        );
      }
    }
    for (final entry in buckets.entries) {
      if (entry.value.isNotEmpty) {
        result.add(
          WhiteboardLibraryGroup(
            name: entry.key,
            items: List<LibraryItem>.unmodifiable(entry.value),
          ),
        );
      }
    }
    return List<WhiteboardLibraryGroup>.unmodifiable(result);
  }

  void _ensureGroupInOrder(String groupName) {
    if (!_groupOrder.contains(groupName)) {
      _groupOrder = <String>[..._groupOrder, groupName];
    }
  }

  void _syncGroupOrder() {
    final activeGroups = <String>{
      for (final item in _items) groupOf(item.id),
    };
    final nextOrder = <String>[
      for (final name in _groupOrder)
        if (activeGroups.contains(name)) name,
    ];
    for (final item in _items) {
      final name = groupOf(item.id);
      if (!nextOrder.contains(name)) {
        nextOrder.add(name);
      }
    }
    _groupOrder = nextOrder;
  }

  static List<LibraryItem> _normalizeLoadedItems(
    List<LibraryItem> rawItems, {
    required int startingIndex,
  }) {
    final normalized = <LibraryItem>[];
    final seenIds = <String>{};
    var counter = startingIndex;

    for (final item in rawItems) {
      if (item.elements.isEmpty) continue;
      var id = item.id.trim();
      if (id.isEmpty) {
        id = ElementId.generate().value;
      } else if (seenIds.contains(id)) {
        continue;
      }
      seenIds.add(id);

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

  static String _resolveGroupName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? defaultGroupName : trimmed;
  }

  Future<void> _persist() async {
    final file = _storageFile;
    if (file == null) return;
    try {
      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final baseSerialized = exportContent(
        format: DocumentFormat.excalidrawLibrary,
      );
      final decoded = jsonDecode(baseSerialized) as Map<String, dynamic>;
      decoded[_metaRootKey] = <String, dynamic>{
        'groupOrder': _groupOrder,
        'itemGroups': <String, String>{
          for (final item in _items) item.id: groupOf(item.id),
        },
      };
      final serialized = jsonEncode(decoded);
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
