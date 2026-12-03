import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Element, SelectionOverlay;
import 'package:markdraw/markdraw.dart' hide TextAlign;

/// [MarkdrawController] subclass providing Slate-specific whiteboard actions
/// (grouping, z-order, alignment, locking, secondary-click suppression, etc.).
class SlateMarkdrawController extends MarkdrawController {
  SlateMarkdrawController({super.config});

  bool _suppressSecondaryPointer = false;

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
  }

  /// Ends secondary pointer suppression after pointer up/cancel.
  void endSecondaryPointerSuppression() {
    _suppressSecondaryPointer = false;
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

  /// Applies an [AlignmentUtils] operation to the currently selected elements.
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
  void onPointerDown(Offset localPosition) {
    if (_suppressSecondaryPointer ||
        editorState.activeToolType == ToolType.laser) {
      return;
    }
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
    super.onPointerUp(localPosition);
  }
}
