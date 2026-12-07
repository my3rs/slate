import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;

/// Raw image payload ready to be decoded and inserted onto the whiteboard.
class SlateImagePayload {
  const SlateImagePayload({
    required this.bytes,
    required this.filename,
  });

  final Uint8List bytes;
  final String filename;
}

/// [MarkdrawController] subclass providing Slate-specific whiteboard actions
/// (grouping, z-order, alignment, locking, secondary-click suppression, etc.).
class SlateMarkdrawController extends MarkdrawController {
  SlateMarkdrawController({
    super.config,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int _kDoubleClickMaxMs = 300;
  static const double _kClickMaxDragDistance = 6.0;
  static const double _kDoubleClickMaxDistance = 18.0;

  final DateTime Function() _clock;
  bool _suppressSecondaryPointer = false;
  bool _isPrimaryPointer = true;
  Offset? _lastPointerDownPosition;
  bool _downHadSpecialMode = false;
  DateTime? _lastBlankClickTime;
  Offset? _lastBlankClickPosition;

  /// Whether at least one element is currently selected.
  bool get hasSelection => selectedElements.isNotEmpty;

  /// Whether exactly one element is currently selected.
  bool get isSingleSelected => selectedElements.length == 1;

  /// Whether at least two elements are selected and can be grouped.
  bool get canGroupSelected => selectedElements.length >= 2;

  /// Whether any currently selected element belongs to a group.
  bool get canUngroupSelected =>
      selectedElements.any((e) => e.groupIds.isNotEmpty);

  /// Whether all currently selected elements are locked.
  bool get isSelectionLocked =>
      selectedElements.isNotEmpty && selectedElements.every((e) => e.locked);

  /// Whether the current selection is a single non-elbowed line/arrow whose
  /// control points can be edited.
  bool get canEditLinearSelected {
    final elements = selectedElements;
    if (elements.length != 1) return false;
    final first = elements.first;
    return first is LineElement && !(first is ArrowElement && first.elbowed);
  }

  /// Suppresses canvas pointer forwarding during secondary mouse button clicks
  /// so right-clicking to open a context menu never mutates selection or draws.
  void beginSecondaryPointerSuppression() {
    _suppressSecondaryPointer = true;
    _clearBlankClickTracking();
  }

  /// Ends secondary pointer suppression after pointer up/cancel.
  void endSecondaryPointerSuppression() {
    _suppressSecondaryPointer = false;
  }

  /// Tracks whether the current pointer gesture was initiated by the primary
  /// (left) mouse button so middle/auxiliary clicks never trigger left-click
  /// shortcuts such as double-click-to-type on blank canvas.
  void setPointerPrimary(bool isPrimary) {
    _isPrimaryPointer = isPrimary;
    if (!isPrimary) {
      _clearBlankClickTracking();
    }
  }

  void _clearBlankClickTracking() {
    _lastBlankClickTime = null;
    _lastBlankClickPosition = null;
  }

  /// Switches to the text tool and enters inline text editing at [localPosition].
  void startTextEditingAtPoint(Offset localPosition) {
    if (viewMode) return;
    _clearBlankClickTracking();
    switchTool(ToolType.text);
    if (editorState.activeToolType != ToolType.text) return;

    final point = toScene(localPosition);
    pushHistory();
    applyResult(activeTool.onPointerDown(point, toolContext));
    applyResult(activeTool.onPointerUp(point, toolContext));
  }

  /// Centers the viewport on [scenePoint] while preserving the current zoom.
  void centerViewportOn(Offset scenePoint, Size canvasSize) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) return;
    final zoom = editorState.viewport.zoom;
    final nextViewport = ViewportState(
      offset: Offset(
        scenePoint.dx - canvasSize.width / (2 * zoom),
        scenePoint.dy - canvasSize.height / (2 * zoom),
      ),
      zoom: zoom,
    );
    applyResult(UpdateViewportResult(nextViewport));
  }

  /// Centers all active scene elements in [canvasSize], keeping zoom at 100%
  /// when the content fits comfortably and scaling down only when it exceeds
  /// the available viewport area.
  bool centerContent(
    Size canvasSize, {
    double horizontalPadding = 64.0,
    double verticalPadding = 88.0,
  }) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) return false;
    final bounds = ExportBounds.compute(editorState.scene, padding: 0);
    if (bounds == null) return false;

    final availableWidth =
        math.max(1.0, canvasSize.width - horizontalPadding * 2);
    final availableHeight =
        math.max(1.0, canvasSize.height - verticalPadding * 2);

    double targetZoom = 1.0;
    if (bounds.size.width > 0 && bounds.size.height > 0) {
      final fitZoom = math.min(
        availableWidth / bounds.size.width,
        availableHeight / bounds.size.height,
      );
      if (fitZoom < 1.0) {
        targetZoom = fitZoom.clamp(config.minZoom, 1.0).toDouble();
      }
    }

    final center = bounds.center;
    final nextViewport = ViewportState(
      offset: Offset(
        center.x - canvasSize.width / (2 * targetZoom),
        center.y - canvasSize.height / (2 * targetZoom),
      ),
      zoom: targetZoom,
    );
    applyResult(UpdateViewportResult(nextViewport));
    return true;
  }

  /// Selects the element (or its outermost group) under [localPosition] when
  /// the user right-clicks an element that is not already in the selection.
  void selectElementAtIfUnselected(Offset localPosition) {
    if (editingTextElementId != null) return;
    final sceneOffset = editorState.viewport.screenToScene(localPosition);
    final hit = editorState.scene.getElementAtPoint(
      Point(sceneOffset.dx, sceneOffset.dy),
    );
    if (hit == null || editorState.selectedIds.contains(hit.id)) return;

    final outermostGid = GroupUtils.outermostGroupId(hit);
    final ids = outermostGid != null
        ? GroupUtils.findGroupMembers(editorState.scene, outermostGid)
            .map((e) => e.id)
            .toSet()
        : <ElementId>{hit.id};
    applyResult(SetSelectionResult(ids));
  }

  /// Groups the currently selected elements (2+) into a new outermost group.
  bool groupSelected() {
    final elements = selectedElements;
    if (elements.length < 2) return false;
    pushHistory();
    final newGroupId = ElementId.generate().value;
    final grouped = GroupUtils.groupElements(elements, newGroupId);
    applyResult(
      CompoundResult(<ToolResult>[
        for (final e in grouped) UpdateElementResult(e),
      ]),
    );
    return true;
  }

  /// Removes the outermost group from all grouped elements in the selection.
  bool ungroupSelected() {
    final groupedElements =
        selectedElements.where((e) => e.groupIds.isNotEmpty).toList();
    if (groupedElements.isEmpty) return false;
    pushHistory();
    final ungrouped = GroupUtils.ungroupElements(groupedElements);
    applyResult(
      CompoundResult(<ToolResult>[
        for (final e in ungrouped) UpdateElementResult(e),
      ]),
    );
    return true;
  }

  /// Duplicates the currently selected elements regardless of active tool.
  bool duplicateSelected() {
    if (selectedElements.isEmpty) return false;
    final result = SelectTool().onKeyEvent(
      'd',
      ctrl: true,
      context: toolContext,
    );
    if (result == null) return false;
    if (isSceneChangingResult(result)) {
      pushHistory();
    }
    applyResult(result);
    return true;
  }

  /// Exposes a [ToolContext] with an empty clipboard so `MarkdrawEditor`'s
  /// built-in `SelectTool` does not synchronously paste elements before
  /// [WhiteboardView] checks the system clipboard for images.
  @override
  ToolContext get toolContext {
    final base = super.toolContext;
    return ToolContext(
      scene: base.scene,
      viewport: base.viewport,
      selectedIds: base.selectedIds,
      clipboard: const <Element>[],
      interactionMode: base.interactionMode,
      isEditingLinear: base.isEditingLinear,
      gridSize: base.gridSize,
      objectsSnapMode: base.objectsSnapMode,
    );
  }

  /// Pastes elements from the whiteboard's internal clipboard regardless of
  /// active tool. Returns true if elements were pasted.
  bool pasteElements() {
    if (editorState.clipboard.isEmpty) return false;
    final result = SelectTool().onKeyEvent(
      'v',
      ctrl: true,
      context: super.toolContext,
    );
    if (result == null) return false;
    if (editorState.activeToolType != ToolType.select) {
      switchTool(ToolType.select);
    }
    if (isSceneChangingResult(result)) {
      pushHistory();
    }
    applyResult(result);
    return true;
  }

  /// Deletes the currently selected elements regardless of active tool.
  bool deleteSelected() {
    if (selectedElements.isEmpty) return false;
    final result = SelectTool().onKeyEvent(
      'Delete',
      context: toolContext,
    );
    if (result == null) return false;
    if (isSceneChangingResult(result)) {
      pushHistory();
    }
    applyResult(result);
    return true;
  }

  /// Toggles the locked state on all currently selected elements.
  bool toggleLockSelected() {
    final elements = selectedElements;
    if (elements.isEmpty) return false;
    final nextLocked = !isSelectionLocked;
    pushHistory();
    final results = <ToolResult>[
      for (final e in elements) UpdateElementResult(e.copyWith(locked: nextLocked)),
    ];
    applyResult(
      results.length == 1 ? results.first : CompoundResult(results),
    );
    return true;
  }

  bool _applyLayerTransform(
    List<Element> Function(Scene scene, Set<ElementId> ids) operation,
  ) {
    final ids = editorState.selectedIds;
    if (ids.isEmpty) return false;
    final updated = operation(editorState.scene, ids);
    if (updated.isEmpty) return false;
    pushHistory();
    applyResult(
      CompoundResult(<ToolResult>[
        for (final e in updated) UpdateElementResult(e),
      ]),
    );
    return true;
  }

  bool sendToBackSelected() => _applyLayerTransform(LayerUtils.sendToBack);

  bool sendBackwardSelected() => _applyLayerTransform(LayerUtils.sendBackward);

  bool bringForwardSelected() => _applyLayerTransform(LayerUtils.bringForward);

  bool bringToFrontSelected() => _applyLayerTransform(LayerUtils.bringToFront);

  /// Aligns the selected elements using an [AlignmentUtils] operation.
  bool alignSelected(List<Element> Function(List<Element>) operation) {
    final elements = selectedElements;
    if (elements.length < 2) return false;
    final updated = operation(elements);
    if (updated.isEmpty) return false;
    pushHistory();
    applyResult(
      CompoundResult(<ToolResult>[
        for (final e in updated) UpdateElementResult(e),
      ]),
    );
    return true;
  }

  /// Decodes and inserts one or more images onto the whiteboard, placing them
  /// centered at [sceneCenter] (or the current viewport center when omitted),
  /// selecting the inserted images, and switching to [ToolType.select].
  ///
  /// Throws if an image cannot be decoded.
  Future<List<ImageElement>> insertImages(
    List<SlateImagePayload> images,
    Size canvasSize, {
    Offset? sceneCenter,
    double maxDimension = 800.0,
    double cascadeOffset = 24.0,
  }) async {
    if (images.isEmpty) return const <ImageElement>[];

    final effectiveSize = (canvasSize.width > 0 && canvasSize.height > 0)
        ? canvasSize
        : const Size(800, 600);
    final baseCenter = sceneCenter ??
        editorState.viewport.screenToScene(
          Offset(effectiveSize.width / 2, effectiveSize.height / 2),
        );

    final results = <ToolResult>[];
    final inserted = <ImageElement>[];
    final insertedIds = <ElementId>{};
    final decodedCacheEntries = <(String, ui.Image)>[];

    try {
      for (int i = 0; i < images.length; i++) {
        final payload = images[i];
        final mimeType = _inferImageMimeType(payload.filename);
        final fileId = _computeFileId(payload.bytes);
        final imageFile = ImageFile(mimeType: mimeType, bytes: payload.bytes);

        final codec = await ui.instantiateImageCodec(payload.bytes);
        late final ui.Image decodedImage;
        try {
          final frame = await codec.getNextFrame();
          decodedImage = frame.image;
        } finally {
          codec.dispose();
        }
        decodedCacheEntries.add((fileId, decodedImage));

        double width = decodedImage.width.toDouble();
        double height = decodedImage.height.toDouble();
        if (width <= 0 || height <= 0) {
          throw const FormatException('Invalid image dimensions');
        }
        if (width > maxDimension || height > maxDimension) {
          final scale = maxDimension / math.max(width, height);
          width *= scale;
          height *= scale;
        }

        final offsetShift = i * cascadeOffset;
        final x = baseCenter.dx - width / 2 + offsetShift;
        final y = baseCenter.dy - height / 2 + offsetShift;

        final element = ImageElement(
          id: ElementId.generate(),
          x: x,
          y: y,
          width: width,
          height: height,
          fileId: fileId,
          mimeType: mimeType,
        );

        results.add(AddFileResult(fileId: fileId, file: imageFile));
        results.add(AddElementResult(element));
        inserted.add(element);
        insertedIds.add(element.id);
      }
    } catch (_) {
      for (final (_, img) in decodedCacheEntries) {
        img.dispose();
      }
      rethrow;
    }

    for (final (fileId, img) in decodedCacheEntries) {
      super.imageCache.putImage(fileId, img);
    }

    if (editorState.activeToolType != ToolType.select) {
      switchTool(ToolType.select);
    }

    pushHistory();
    applyResult(
      CompoundResult(<ToolResult>[
        ...results,
        SetSelectionResult(insertedIds),
      ]),
    );
    return inserted;
  }

  /// Convenience wrapper for inserting a single image.
  Future<ImageElement?> insertImage(
    Uint8List bytes,
    String filename,
    Size canvasSize, {
    Offset? sceneCenter,
  }) async {
    final inserted = await insertImages(
      <SlateImagePayload>[SlateImagePayload(bytes: bytes, filename: filename)],
      canvasSize,
      sceneCenter: sceneCenter,
    );
    return inserted.isEmpty ? null : inserted.first;
  }

  /// Exports the scene (or current selection) as PNG bytes, ensuring all
  /// [ImageElement] bitmaps are decoded and passed to [StaticCanvasPainter].
  @override
  Future<Uint8List?> exportPng({
    int scale = 2,
    bool selectedOnly = true,
  }) async {
    final scene = editorState.scene;
    final selectedIds = selectedOnly && editorState.selectedIds.isNotEmpty
        ? editorState.selectedIds
        : null;
    final bounds = ExportBounds.compute(scene, selectedIds: selectedIds);
    if (bounds == null) return null;

    final resolved = <String, ui.Image>{...?resolveImages()};
    final tempDecoded = <ui.Image>[];
    for (final entry in scene.files.entries) {
      if (resolved.containsKey(entry.key)) continue;
      try {
        final codec = await ui.instantiateImageCodec(entry.value.bytes);
        try {
          final frame = await codec.getNextFrame();
          resolved[entry.key] = frame.image;
          tempDecoded.add(frame.image);
        } finally {
          codec.dispose();
        }
      } catch (_) {
        // Leave missing/corrupt images to fall back to the placeholder renderer.
      }
    }

    try {
      final width = bounds.size.width * scale;
      final height = bounds.size.height * scale;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final bgColor = parseColor(canvasBackgroundColor);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width, height),
        ui.Paint()..color = bgColor,
      );

      final viewport = ViewportState(
        offset: Offset(bounds.left, bounds.top),
        zoom: scale.toDouble(),
      );
      final painter = StaticCanvasPainter(
        scene: scene,
        adapter: adapter,
        viewport: viewport,
        resolvedImages: resolved.isEmpty ? null : resolved,
      );
      painter.paint(canvas, Size(width, height));

      final picture = recorder.endRecording();
      final image = await picture.toImage(width.ceil(), height.ceil());
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();

      return byteData?.buffer.asUint8List();
    } finally {
      for (final img in tempDecoded) {
        img.dispose();
      }
    }
  }

  static String _inferImageMimeType(String filename) {
    final dot = filename.lastIndexOf('.');
    final ext = dot >= 0 ? filename.substring(dot + 1).toLowerCase() : '';
    return switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      _ => 'image/png',
    };
  }

  /// Deterministic content-addressed hex digest used as an image fileId.
  static String _computeFileId(Uint8List bytes) {
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (int i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (b + (i & 0xff)) & 0xff;
      h2 = (h2 * 0x01000193) & 0xffffffff;
    }
    h1 ^= bytes.length & 0xffffffff;
    h1 = (h1 * 0x01000193) & 0xffffffff;
    return '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}';
  }

  @override
  SelectionOverlay? buildSelectionOverlay() {
    final overlay = super.buildSelectionOverlay();
    if (overlay == null || overlay.elementBounds.isEmpty) {
      return overlay;
    }
    final selected = selectedElements;
    if (_isSingleGroupSelection(selected)) {
      return SelectionOverlay(
        bounds: overlay.bounds,
        handles: overlay.handles,
        angle: overlay.angle,
        isLocked: overlay.isLocked,
        showBoundingBox: overlay.showBoundingBox,
        elementBounds: const <ElementSelectionBounds>[],
      );
    }
    return overlay;
  }

  static bool _isSingleGroupSelection(List<Element> selected) {
    if (selected.length < 2) return false;
    final firstGroups = selected.first.groupIds;
    if (firstGroups.isEmpty) return false;
    for (final gid in firstGroups) {
      if (selected.every((e) => e.groupIds.contains(gid))) {
        return true;
      }
    }
    return false;
  }

  @override
  MouseCursor get cursorForTool {
    if (editorState.activeToolType == ToolType.laser) {
      return SystemMouseCursors.none;
    }
    return super.cursorForTool;
  }

  @override
  void switchTool(ToolType type) {
    _clearBlankClickTracking();
    super.switchTool(type);
  }

  @override
  void onPointerSignal(PointerSignalEvent event) {
    _clearBlankClickTracking();
    super.onPointerSignal(event);
  }

  @override
  void onPointerDown(Offset localPosition) {
    if (_suppressSecondaryPointer ||
        editorState.activeToolType == ToolType.laser) {
      return;
    }
    _lastPointerDownPosition = localPosition;
    final point = toScene(localPosition);
    _downHadSpecialMode = linkToElementMode ||
        isLinkEditorOpen ||
        editingFrameLabelId != null ||
        hitTestLinkIcon(point) != null;
    super.onPointerDown(localPosition);
  }

  @override
  void onPointerMove(Offset localPosition, Offset delta) {
    if (_suppressSecondaryPointer ||
        editorState.activeToolType == ToolType.laser) {
      return;
    }
    super.onPointerMove(localPosition, delta);
  }

  @override
  void onPointerUp(Offset localPosition) {
    if (_suppressSecondaryPointer ||
        editorState.activeToolType == ToolType.laser) {
      return;
    }
    final wasPrimary = _isPrimaryPointer;
    final wasSelectTool = editorState.activeToolType == ToolType.select;
    final downPos = _lastPointerDownPosition;
    final downHadSpecialMode = _downHadSpecialMode;
    _isPrimaryPointer = true;
    _lastPointerDownPosition = null;
    _downHadSpecialMode = false;

    super.onPointerUp(localPosition);

    if (!wasPrimary ||
        !wasSelectTool ||
        viewMode ||
        downHadSpecialMode ||
        downPos == null) {
      _clearBlankClickTracking();
      return;
    }

    if ((localPosition - downPos).distance > _kClickMaxDragDistance) {
      _clearBlankClickTracking();
      return;
    }

    if (editingTextElementId != null ||
        editingFrameLabelId != null ||
        isEditingLinear ||
        isLinkEditorOpen ||
        editorState.selectedIds.isNotEmpty) {
      _clearBlankClickTracking();
      return;
    }

    final point = toScene(localPosition);
    if (hitTestFrameLabel(point) != null ||
        editorState.scene.getElementAtPoint(point) != null) {
      _clearBlankClickTracking();
      return;
    }

    final now = _clock();
    final lastTime = _lastBlankClickTime;
    final lastPos = _lastBlankClickPosition;
    final isDoubleClick = lastTime != null &&
        lastPos != null &&
        now.difference(lastTime).inMilliseconds < _kDoubleClickMaxMs &&
        (localPosition - lastPos).distance <= _kDoubleClickMaxDistance;

    if (isDoubleClick) {
      startTextEditingAtPoint(localPosition);
    } else {
      _lastBlankClickTime = now;
      _lastBlankClickPosition = localPosition;
    }
  }
}
