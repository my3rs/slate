import 'dart:convert';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/app/slate_shell.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/core/theme/slate_tokens.dart';
import 'package:slate/core/widgets/canvas_floating_bar.dart';
import 'package:slate/core/widgets/m3e_connected_button_group.dart';
import 'package:slate/core/widgets/m3e_split_button.dart';
import 'package:slate/data/storage/local_file_repository.dart';
import 'package:slate/features/mindmap/widgets/mindmap_floating_toolbar.dart';
import 'package:slate/features/whiteboard/widgets/whiteboard_floating_toolbar.dart';
import 'package:slate/features/workspace/widgets/slate_settings_dialog.dart';
import 'package:slate/features/workspace/widgets/slate_sidebar.dart';
import 'package:slate/features/workspace/widgets/slate_top_bar.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

void main() {
  group('WorkspaceController', () {
    test('initializes with a single untitled whiteboard tab', () {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      expect(controller.tabs.length, 1);
      expect(controller.activeTab?.type, DocumentType.whiteboard);
      expect(controller.activeTab?.isDirty, isFalse);
      controller.dispose();
    });

    test('creates, switches, cycles, marks dirty, and closes tabs safely', () {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      controller.createTab(DocumentType.mindmap);

      expect(controller.tabs.length, 2);
      expect(controller.activeIndex, 1);
      expect(controller.activeTab?.type, DocumentType.mindmap);

      controller.selectNextTab();
      expect(controller.activeIndex, 0);
      controller.selectPreviousTab();
      expect(controller.activeIndex, 1);

      final mindMapId = controller.activeTab!.id;
      controller.markDirty(mindMapId);
      expect(controller.activeTab?.isDirty, isTrue);

      controller.closeTab(1);
      expect(controller.tabs.length, 1);
      expect(controller.activeIndex, 0);

      // Closing the last tab leaves the workspace empty without spawning new tabs.
      controller.togglePresentationMode();
      expect(controller.isPresentationMode, isTrue);

      controller.closeTab(0);
      expect(controller.tabs, isEmpty);
      expect(controller.activeIndex, -1);
      expect(controller.activeTab, isNull);
      expect(controller.isPresentationMode, isFalse);

      // Repeated closeTab calls on an empty workspace are safe no-ops and
      // cannot enter presentation mode without an open tab.
      controller.closeTab(0);
      expect(controller.tabs, isEmpty);
      controller.togglePresentationMode();
      expect(controller.isPresentationMode, isFalse);

      // Creating a new tab from empty state activates it at index 0.
      controller.createTab(DocumentType.whiteboard);
      expect(controller.tabs.length, 1);
      expect(controller.activeIndex, 0);
      expect(controller.activeTab?.type, DocumentType.whiteboard);
      controller.dispose();
    });

    test('toggles presentation, sidebar, auto-save, and theme', () {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      expect(controller.isPresentationMode, isFalse);
      expect(controller.isSidebarOpen, isFalse);
      expect(controller.autoSaveEnabled, isTrue);

      controller.toggleSidebar();
      expect(controller.isSidebarOpen, isTrue);

      controller.toggleAutoSave();
      expect(controller.autoSaveEnabled, isFalse);

      controller.togglePresentationMode();
      expect(controller.isPresentationMode, isTrue);

      controller.exitPresentationMode();
      expect(controller.isPresentationMode, isFalse);

      controller.toggleThemeMode(Brightness.light);
      expect(controller.themeMode, ThemeMode.dark);

      expect(controller.sidebarWidth, WorkspaceController.defaultSidebarWidth);
      controller.setSidebarWidth(320);
      expect(controller.sidebarWidth, 320);
      controller.setSidebarWidth(50);
      expect(controller.sidebarWidth, WorkspaceController.minSidebarWidth);
      controller.setSidebarWidth(900);
      expect(controller.sidebarWidth, WorkspaceController.maxSidebarWidth);
      controller.resetSidebarWidth();
      expect(controller.sidebarWidth, WorkspaceController.defaultSidebarWidth);
      controller.dispose();
    });
  });

  group('LocalFileRepository', () {
    test('wraps and unwraps .slate.mm.json envelope cleanly', () {
      const repo = LocalFileRepository();
      final nativeJson = jsonEncode(<String, dynamic>{
        'nodeData': <String, dynamic>{
          'id': 'root',
          'topic': '数据结构',
          'children': <dynamic>[],
        },
      });

      final wrapped = repo.wrapMindMapPayload(nativeJson);
      final decodedEnvelope = jsonDecode(wrapped) as Map<String, dynamic>;
      expect(
        decodedEnvelope['format'],
        LocalFileRepository.mindMapEnvelopeFormat,
      );
      expect(decodedEnvelope['schemaVersion'], 1);

      final unwrapped = repo.unwrapMindMapPayload(wrapped);
      expect(unwrapped, isNotNull);
      expect(
        (unwrapped!['nodeData'] as Map<String, dynamic>)['topic'],
        '数据结构',
      );
    });
  });

  group('SlateTheme', () {
    test('provides Tech Blue M3E tokens', () {
      final light = SlateTheme.light();
      final dark = SlateTheme.dark();

      expect(light.useMaterial3, isTrue);
      expect(dark.useMaterial3, isTrue);
      expect(light.extension<SlateDesignTokens>(), isNotNull);
      expect(dark.extension<SlateDesignTokens>(), isNotNull);
      expect(
        light.extension<SlateDesignTokens>()?.canvasBackgroundHex,
        '#fafbfd',
      );
      expect(
        dark.extension<SlateDesignTokens>()?.canvasBackgroundHex,
        '#111622',
      );
      expect(light.colorScheme.primary, SlateTheme.techBlueSeed);

      // Every neutral surface across light & dark schemes must remain cool-toned
      // (G >= R and B >= G) with zero lavender/reddish color cast.
      for (final cs in <ColorScheme>[light.colorScheme, dark.colorScheme]) {
        for (final surface in <Color>[
          cs.surface,
          cs.surfaceContainerLowest,
          cs.surfaceContainerLow,
          cs.surfaceContainer,
          cs.surfaceContainerHigh,
          cs.surfaceContainerHighest,
        ]) {
          expect(surface.g, greaterThanOrEqualTo(surface.r));
          expect(surface.b, greaterThanOrEqualTo(surface.g));
        }
      }
    });
  });

  group('SlateSettingsDialog', () {
    testWidgets('switches cleanly between general, storage, and security panes',
        (tester) async {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(960, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: SlateSettingsDialog(workspace: controller),
          ),
        ),
      );

      // Default pane: General & Appearance (aligned to top, not vertically centered)
      expect(find.text('工作区偏好'), findsOneWidget);
      expect(find.text('默认存储位置'), findsNothing);
      expect(find.text('凭据加密与设备信任'), findsNothing);

      final headerBottom =
          tester.getBottomLeft(find.byIcon(Icons.close_rounded)).dy;
      final firstLabelTop = tester.getTopLeft(find.text('工作区偏好')).dy;
      expect(firstLabelTop - headerBottom, lessThan(32));

      // Theme selector uses M3EConnectedButtonGroup with 浅色 / 深色 / 系统
      expect(
        find.byType(M3EConnectedButtonGroup<ThemeMode>),
        findsOneWidget,
      );
      expect(find.text('浅色'), findsOneWidget);
      expect(find.text('深色'), findsOneWidget);
      expect(find.text('系统'), findsOneWidget);

      await tester.tap(find.text('系统'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, ThemeMode.system);
      expect(find.text('跟随系统外观设置'), findsOneWidget);

      // Switch to Storage & Sync
      await tester.tap(find.text('存储与同步'));
      await tester.pumpAndSettle();
      expect(find.text('默认存储位置'), findsOneWidget);
      expect(find.text('工作区偏好'), findsNothing);
      expect(
        find.byType(M3EConnectedButtonGroup<StorageSourceMode>),
        findsOneWidget,
      );

      await tester.tap(find.text('WebDAV'));
      await tester.pumpAndSettle();
      expect(controller.storageSourceMode, StorageSourceMode.webdav);

      // Switch to Data & Security
      await tester.tap(find.text('数据与安全'));
      await tester.pumpAndSettle();
      expect(find.text('凭据加密与设备信任'), findsOneWidget);
      expect(find.text('信任当前设备'), findsOneWidget);

      // Switch to About
      await tester.tap(find.text('关于 Slate'));
      await tester.pumpAndSettle();
      expect(
        find.text('v${SlateSettingsDialog.resolveAppVersion()}'),
        findsOneWidget,
      );
      expect(SlateSettingsDialog.resolveAppVersion('v1.2.3'), '1.2.3');
      expect(
        SlateSettingsDialog.resolveAppVersion('V1.2.3-beta.1'),
        '1.2.3-beta.1',
      );
      expect(SlateSettingsDialog.resolveAppVersion(''), '0.1.0');
    });
  });

  group('M3ESplitButton', () {
    testWidgets('morphs on hover and flips chevron + morphs to circle on open',
        (tester) async {
      String? selectedAction;

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: M3ESplitButton<String>(
                icon: Icons.save_outlined,
                label: '保存',
                primaryTooltip: '保存',
                menuTooltip: '更多',
                onPrimaryPressed: () {},
                onSelected: (v) => selectedAction = v,
                itemBuilder: (_) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'save_as',
                    child: Text('另存为'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      AnimatedRotation rotation() =>
          tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
      expect(rotation().turns, 0.0);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      // Hover leading half -> inner right corner morphs from 4 -> 10
      await gesture.moveTo(tester.getCenter(find.text('保存')));
      await tester.pumpAndSettle();

      final leadingContainer = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .first;
      expect(
        ((leadingContainer.decoration! as BoxDecoration).borderRadius!
                as BorderRadius)
            .topRight
            .x,
        10.0,
      );

      // Hover trailing half -> inner left corner morphs from 4 -> 10
      final arrowFinder = find.byIcon(Icons.keyboard_arrow_down_rounded);
      await gesture.moveTo(tester.getCenter(arrowFinder));
      await tester.pumpAndSettle();

      AnimatedContainer trailingContainer() => tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .last;
      expect(
        ((trailingContainer().decoration! as BoxDecoration).borderRadius!
                as BorderRadius)
            .topLeft
            .x,
        10.0,
      );

      // Open menu -> chevron rotates 180° (0.5 turns) & trailing morphs to full circle (17.0)
      // without shifting the leading button's position.
      final leadingRectBeforeOpen = tester.getRect(find.text('保存'));
      await tester.tap(arrowFinder);
      await tester.pumpAndSettle();

      expect(tester.getRect(find.text('保存')), leadingRectBeforeOpen);
      expect(rotation().turns, 0.5);
      expect(
        ((trailingContainer().decoration! as BoxDecoration).borderRadius!
                as BorderRadius)
            .topLeft
            .x,
        17.0,
      );

      // Select menu item -> closes menu and resets chevron; moving pointer away resets hover shape
      await tester.tap(find.text('另存为'));
      await tester.pumpAndSettle();

      expect(selectedAction, 'save_as');
      expect(rotation().turns, 0.0);

      await gesture.moveTo(Offset.zero);
      await tester.pumpAndSettle();

      expect(
        ((trailingContainer().decoration! as BoxDecoration).borderRadius!
                as BorderRadius)
            .topLeft
            .x,
        4.0,
      );
    });
  });

  group('SlateShell exit confirmation', () {
    testWidgets('allows immediate exit when clean, prompts when dirty',
        (tester) async {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          builder: (context, child) {
            // ignore: deprecated_member_use
            return MaterialUiCompatibilityBridge(child: child!);
          },
          home: SlateShell(workspace: controller),
        ),
      );
      await tester.pump();

      // Dismiss first-run dialog if present on host machine.
      final localModeFinder = find.text('本机模式');
      if (localModeFinder.evaluate().isNotEmpty) {
        await tester.tap(localModeFinder);
        await tester.pumpAndSettle();
      }

      // Clean state -> immediate exit without dialog.
      final cleanResponse = await tester.binding.handleRequestAppExit();
      expect(cleanResponse, AppExitResponse.exit);

      // Mark active tab dirty -> exit request should prompt dialog.
      controller.markDirty(controller.activeTab!.id);
      await tester.pump();

      final cancelFuture = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(find.text('有未保存的改动'), findsOneWidget);
      expect(find.text('保存并退出'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await cancelFuture, AppExitResponse.cancel);

      // Choosing '不保存' permits exit.
      final discardFuture = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text('不保存'));
      await tester.pumpAndSettle();
      expect(await discardFuture, AppExitResponse.exit);
    });
  });

  group('SlateShell sidebar resize', () {
    testWidgets('resizes sidebar via mouse drag, clamps bounds, and resets on double tap',
        (tester) async {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      controller.toggleSidebar();
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          builder: (context, child) {
            // ignore: deprecated_member_use
            return MaterialUiCompatibilityBridge(child: child!);
          },
          home: SlateShell(workspace: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss first-run dialog if present on host machine.
      final localModeFinder = find.text('本机模式');
      if (localModeFinder.evaluate().isNotEmpty) {
        await tester.tap(localModeFinder);
        await tester.pumpAndSettle();
      }

      final sidebarFinder = find.byType(SlateSidebar);
      final handleFinder =
          find.byKey(const ValueKey<String>('sidebar_resize_handle'));
      final toggleFinder =
          find.byKey(const ValueKey<String>('sidebar_toggle_button'));

      final toggleRectWhileOpen = tester.getRect(toggleFinder);
      expect(tester.getSize(sidebarFinder).width, 248.0);

      // Drag right by 80px -> width becomes 328px.
      final dragRight = await tester.startGesture(
        tester.getCenter(handleFinder),
        kind: PointerDeviceKind.mouse,
      );
      await dragRight.moveBy(const Offset(20, 0));
      await tester.pump();
      await dragRight.moveBy(const Offset(60, 0));
      await tester.pump();
      await dragRight.up();
      await tester.pumpAndSettle();

      expect(controller.sidebarWidth, closeTo(328.0, 2.0));
      expect(tester.getSize(sidebarFinder).width, closeTo(328.0, 2.0));

      // Drag far left -> clamps to minSidebarWidth (180px).
      final dragLeft = await tester.startGesture(
        tester.getCenter(handleFinder),
        kind: PointerDeviceKind.mouse,
      );
      await dragLeft.moveBy(const Offset(-20, 0));
      await tester.pump();
      await dragLeft.moveBy(const Offset(-280, 0));
      await tester.pump();
      await dragLeft.up();
      await tester.pumpAndSettle();

      expect(controller.sidebarWidth, WorkspaceController.minSidebarWidth);
      expect(
        tester.getSize(sidebarFinder).width,
        WorkspaceController.minSidebarWidth,
      );

      // Drag far right -> clamps to maxSidebarWidth (480px).
      final dragFarRight = await tester.startGesture(
        tester.getCenter(handleFinder),
        kind: PointerDeviceKind.mouse,
      );
      await dragFarRight.moveBy(const Offset(20, 0));
      await tester.pump();
      await dragFarRight.moveBy(const Offset(480, 0));
      await tester.pump();
      await dragFarRight.up();
      await tester.pumpAndSettle();

      expect(controller.sidebarWidth, WorkspaceController.maxSidebarWidth);
      expect(
        tester.getSize(sidebarFinder).width,
        WorkspaceController.maxSidebarWidth,
      );

      // Double tap handle -> resets to default width (248px).
      final center = tester.getCenter(handleFinder);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      expect(controller.sidebarWidth, WorkspaceController.defaultSidebarWidth);
      expect(
        tester.getSize(sidebarFinder).width,
        WorkspaceController.defaultSidebarWidth,
      );

      // Toggle button stays at the exact same position after resizing and collapsing.
      expect(tester.getRect(toggleFinder), toggleRectWhileOpen);
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(controller.isSidebarOpen, isFalse);
      expect(tester.getRect(toggleFinder), toggleRectWhileOpen);
    });
  });

  group('Bottom-right view toolbars zoom controls', () {
    testWidgets(
        'WhiteboardViewToolbar triggers zoom out, reset, zoom in and respects disabled bounds',
        (tester) async {
      var zoomOutCount = 0;
      var zoomInCount = 0;
      var resetCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: WhiteboardViewToolbar(
                zoom: 1.25,
                onZoomOut: () => zoomOutCount++,
                onZoomIn: () => zoomInCount++,
                onResetZoom: () => resetCount++,
                onZoomToFit: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('125%'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.tap(find.text('125%'));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();

      expect(zoomOutCount, 1);
      expect(resetCount, 1);
      expect(zoomInCount, 1);

      // Disabled bounds (null callbacks)
      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: WhiteboardViewToolbar(
                zoom: 0.1,
                onZoomOut: null,
                onZoomIn: null,
                onResetZoom: () => resetCount++,
                onZoomToFit: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('10%'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();
      expect(zoomOutCount, 1);
      expect(zoomInCount, 1);
    });

    testWidgets('MindMapViewToolbar renders zoom percentage and triggers zoom actions',
        (tester) async {
      var zoomOutCount = 0;
      var zoomInCount = 0;
      var resetCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: MindMapViewToolbar(
                isFocusMode: false,
                isReadOnly: false,
                isStylePanelOpen: false,
                zoom: 0.8,
                onToggleStylePanel: () {},
                onToggleFocusMode: () {},
                onToggleReadOnly: () {},
                onZoomOut: () => zoomOutCount++,
                onZoomIn: () => zoomInCount++,
                onResetZoom: () => resetCount++,
                onCenterView: () {},
                onFitToView: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('80%'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.tap(find.text('80%'));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();

      expect(zoomOutCount, 1);
      expect(resetCount, 1);
      expect(zoomInCount, 1);
    });

    testWidgets(
        'Bottom-right view toolbars match CanvasHistoryBar height inside CanvasBottomBarDock',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: CanvasBottomBarDock(
                leading: CanvasHistoryBar(onUndo: () {}, onRedo: () {}),
                trailing: WhiteboardViewToolbar(
                  zoom: 1.0,
                  onZoomOut: () {},
                  onZoomIn: () {},
                  onResetZoom: () {},
                  onZoomToFit: () {},
                ),
              ),
            ),
          ),
        ),
      );

      final historyHeight =
          tester.getSize(find.byType(CanvasHistoryBar)).height;
      final whiteboardToolbarHeight =
          tester.getSize(find.byType(WhiteboardViewToolbar)).height;
      expect(whiteboardToolbarHeight, historyHeight);
    });

    testWidgets('SlateTopBar tabs and close buttons respond to hover',
        (tester) async {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);
      controller.createTab(DocumentType.mindmap);

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: SlateTopBar(
              workspace: controller,
              onOpen: () {},
              onSave: () {},
              onSaveAs: () {},
              onRequestCloseTab: (_) {},
              onExportAction: (_) {},
              onShowShortcutsHelp: () {},
              onOpenSettings: () {},
            ),
          ),
        ),
      );

      final inactiveTitle = controller.tabs.first.title;
      final inactiveTabContainerFinder = find
          .ancestor(
            of: find.text(inactiveTitle),
            matching: find.byType(AnimatedContainer),
          )
          .first;

      BoxDecoration readDecoration(Finder finder) =>
          tester.widget<AnimatedContainer>(finder).decoration! as BoxDecoration;

      final restDecoration = readDecoration(inactiveTabContainerFinder);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      await tester.pump();

      await gesture.moveTo(tester.getCenter(find.text(inactiveTitle)));
      await tester.pumpAndSettle();

      final hoveredDecoration = readDecoration(inactiveTabContainerFinder);
      expect(hoveredDecoration.color, isNot(restDecoration.color));
      expect(
        hoveredDecoration.borderRadius,
        isNot(restDecoration.borderRadius),
      );

      final firstCloseIcon = find.byIcon(Icons.close_rounded).first;
      final closeContainerFinder = find
          .ancestor(
            of: firstCloseIcon,
            matching: find.byType(AnimatedContainer),
          )
          .first;
      expect(readDecoration(closeContainerFinder).color, Colors.transparent);

      await gesture.moveTo(tester.getCenter(firstCloseIcon));
      await tester.pumpAndSettle();
      expect(
        readDecoration(closeContainerFinder).color,
        isNot(Colors.transparent),
      );

      await gesture.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(readDecoration(inactiveTabContainerFinder).color,
          restDecoration.color);
      expect(readDecoration(closeContainerFinder).color, Colors.transparent);
    });

    testWidgets(
        'SlateTopBar WindowDragArea drags window without leaking pointer events to canvas',
        (tester) async {
      const windowChannel = MethodChannel('slate/window');
      final windowCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowChannel,
        (call) async {
          windowCalls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(windowChannel, null),
      );

      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);

      int canvasPointerDownCount = 0;
      int canvasPointerMoveCount = 0;

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => canvasPointerDownCount++,
                    onPointerMove: (_) => canvasPointerMoveCount++,
                    child: const SizedBox.expand(),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SlateTopBar(
                    workspace: controller,
                    showWindowsCaptionButtons: true,
                    onOpen: () {},
                    onSave: () {},
                    onSaveAs: () {},
                    onRequestCloseTab: (_) {},
                    onExportAction: (_) {},
                    onShowShortcutsHelp: () {},
                    onOpenSettings: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Drag in the empty title bar space between the tabs and trailing controls.
      const dragStart = Offset(640, 26);
      final gesture = await tester.startGesture(
        dragStart,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(windowCalls, contains('startDragging'));
      expect(canvasPointerDownCount, 0);
      expect(canvasPointerMoveCount, 0);
    });
  });

  group('SlateShell empty workspace state', () {
    testWidgets('closes the last tab cleanly and shows empty workspace actions',
        (tester) async {
      final controller = WorkspaceController(
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          builder: (context, child) {
            // ignore: deprecated_member_use
            return MaterialUiCompatibilityBridge(child: child!);
          },
          home: SlateShell(workspace: controller),
        ),
      );
      await tester.pump();

      final localModeFinder = find.text('本机模式');
      if (localModeFinder.evaluate().isNotEmpty) {
        await tester.tap(localModeFinder);
        await tester.pumpAndSettle();
      }

      expect(controller.tabs.length, 1);
      expect(find.text('暂无打开的画布'), findsNothing);

      // Close the last tab via the tab close button.
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      expect(controller.tabs, isEmpty);
      expect(controller.activeTab, isNull);
      expect(find.text('暂无打开的画布'), findsOneWidget);
      expect(find.text('新建白板'), findsOneWidget);
      expect(find.text('新建导图'), findsOneWidget);

      // Top bar Save button is disabled while menu remains accessible without
      // document-only actions.
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();
      expect(find.text('打开文件'), findsAtLeastNWidgets(1));
      expect(find.text('另存为'), findsNothing);
      expect(find.text('导出...'), findsNothing);
      expect(find.text('演示模式'), findsNothing);

      // Dismiss popup menu by tapping outside.
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();

      // Creating a mindmap from empty state restores the canvas.
      await tester.tap(find.text('新建导图'));
      await tester.pumpAndSettle();
      expect(controller.tabs.length, 1);
      expect(controller.activeTab?.type, DocumentType.mindmap);
      expect(find.text('暂无打开的画布'), findsNothing);
    });
  });
}
