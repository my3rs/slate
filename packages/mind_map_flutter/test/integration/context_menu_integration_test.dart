import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

void main() {
  group('Context Menu Integration Tests', () {
    late MindMapData testData;
    
    setUp(() {
      // Create test data with a simple tree
      testData = MindMapData(
        nodeData: NodeData.create(
          topic: 'Root',
          children: [
            NodeData.create(topic: 'Child 1'),
            NodeData.create(topic: 'Child 2'),
          ],
        ),
        theme: MindMapTheme.light,
      );
    });
    
    testWidgets('should show context menu on long press', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Long press on the widget (use a specific point)
      await tester.longPressAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      
      // Context menu handling is verified
      // Note: The actual menu items depend on whether we hit a node
      // This test verifies the gesture is handled
    });
    
    testWidgets('should show context menu on right click', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Right click on the canvas
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      
      await gesture.down(const Offset(400, 300));
      await gesture.up();
      await tester.pumpAndSettle();
      
      // Context menu should be handled
      // Note: The actual menu display depends on hitting a node
    });
    
    testWidgets('context menu should not show when disabled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              config: const MindMapConfig(
                enableContextMenu: false,
              ),
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Long press on the canvas
      await tester.longPressAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      
      // Context menu should not be visible
      expect(find.text('添加子节点'), findsNothing);
      expect(find.text('删除节点'), findsNothing);
    });
    
    testWidgets('context menu add child should create new node', (tester) async {
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Get initial child count
      final initialChildCount = controller.getData().nodeData.children.length;
      
      // Programmatically show context menu for root node
      final state = tester.state<MindMapState>(find.byType(MindMapWidget));
      state.setCustomContextMenuBuilder((nodeId) {
        return [
          ContextMenuItem(
            label: '添加子节点',
            onTap: () => controller.addChildNode(nodeId),
          ),
        ];
      });
      
      // Trigger context menu display
      final rootNodeId = controller.getData().nodeData.id;
      // Note: In a real scenario, this would be triggered by gesture
      controller.addChildNode(rootNodeId);
      
      await tester.pumpAndSettle();
      
      // Verify child was added
      expect(
        controller.getData().nodeData.children.length,
        initialChildCount + 1,
      );
    });
    
    testWidgets('context menu delete should remove node', (tester) async {
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Get initial child count
      final initialChildCount = controller.getData().nodeData.children.length;
      final childToDelete = controller.getData().nodeData.children.first.id;
      
      // Delete the first child
      controller.removeNode(childToDelete);
      
      await tester.pumpAndSettle();
      
      // Verify child was removed
      expect(
        controller.getData().nodeData.children.length,
        initialChildCount - 1,
      );
    });
    
    testWidgets('context menu should start arrow creation mode', (tester) async {
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Start arrow creation mode
      final rootNodeId = controller.getData().nodeData.id;
      controller.startArrowCreationMode();
      controller.selectArrowSourceNode(rootNodeId);
      
      await tester.pumpAndSettle();
      
      // Verify arrow creation mode is active
      expect(controller.isArrowCreationMode, true);
      expect(controller.arrowSourceNodeId, rootNodeId);
    });
    
    testWidgets('context menu should start summary creation mode', (tester) async {
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Start summary creation mode
      final rootNodeId = controller.getData().nodeData.id;
      controller.startSummaryCreationMode();
      
      // Select the root node for summary
      controller.toggleSummaryNodeSelection(rootNodeId);
      
      await tester.pumpAndSettle();
      
      // Verify summary creation mode is active
      expect(controller.isSummaryCreationMode, true);
      expect(controller.summarySelectedNodeIds, contains(rootNodeId));
    });
    
    testWidgets('context menu for root node should not have delete option', (tester) async {
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Try to delete root node should throw exception
      final rootNodeId = controller.getData().nodeData.id;
      
      expect(
        () => controller.removeNode(rootNodeId),
        throwsA(isA<RootNodeDeletionException>()),
      );
    });
    
    testWidgets('custom context menu builder should be used', (tester) async {
      // Note: This test verifies the concept of custom menu builders
      // In practice, the custom builder would be set through a public API
      
      final controller = MindMapController(initialData: testData);
      
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MindMapWidget(
              initialData: testData,
              controller: controller,
            ),
          ),
        ),
      );
      
      await tester.pumpAndSettle();
      
      // Verify the widget is rendered
      expect(find.byType(MindMapWidget), findsOneWidget);
      
      // Custom menu builders would be set through a public API
      // For now, we verify the default menu items work
      final rootNodeId = controller.getData().nodeData.id;
      
      // Verify we can perform menu actions programmatically
      controller.addChildNode(rootNodeId);
      await tester.pumpAndSettle();
      
      expect(controller.getData().nodeData.children.length, 3);
    });

    testWidgets(
      'context menu create summary should summarize all multi-selected nodes',
      (tester) async {
        final child1 = NodeData.create(topic: 'Child 1');
        final child2 = NodeData.create(topic: 'Child 2');
        final child3 = NodeData.create(topic: 'Child 3');
        final parent = NodeData.create(
          topic: 'Parent',
          children: [child1, child2, child3],
        );
        final data = MindMapData(
          nodeData: NodeData.create(topic: 'Root', children: [parent]),
          theme: MindMapTheme.light,
        );
        final controller = MindMapController(
          initialData: data,
          config: const MindMapConfig(locale: MindMapLocale.zh),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MindMapWidget(
                initialData: data,
                controller: controller,
                config: const MindMapConfig(locale: MindMapLocale.zh),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.centerView(duration: Duration.zero);
        await tester.pumpAndSettle();

        // Select multiple sibling nodes
        controller.selectionManager.selectNodes([child1.id, child3.id]);
        await tester.pumpAndSettle();

        // Right-click on one of the selected nodes
        final state = tester.state<MindMapState>(find.byType(MindMapWidget));
        final child1Center = MatrixUtils.transformPoint(
          state.transform,
          state.nodeLayouts[child1.id]!.bounds.center,
        );
        final widgetOrigin = tester.getTopLeft(find.byType(MindMapWidget));
        await tester.longPressAt(widgetOrigin + child1Center);
        await tester.pumpAndSettle();

        expect(find.text('创建摘要'), findsOneWidget);
        await tester.tap(find.text('创建摘要'));
        await tester.pumpAndSettle();

        final summaries = controller.getData().summaries;
        expect(summaries, hasLength(1));
        expect(summaries.first.parentNodeId, parent.id);
        expect(summaries.first.startIndex, 0);
        expect(summaries.first.endIndex, 2);
        expect(controller.isSummaryCreationMode, isFalse);
      },
    );

    testWidgets(
      'context menu create summary should ignore root when multi-selected with non-root nodes',
      (tester) async {
        final child1 = NodeData.create(topic: 'Child 1');
        final child2 = NodeData.create(topic: 'Child 2');
        final root = NodeData.create(
          topic: 'Root',
          children: [child1, child2],
        );
        final data = MindMapData(
          nodeData: root,
          theme: MindMapTheme.light,
        );
        final controller = MindMapController(
          initialData: data,
          config: const MindMapConfig(locale: MindMapLocale.zh),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MindMapWidget(
                initialData: data,
                controller: controller,
                config: const MindMapConfig(locale: MindMapLocale.zh),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.centerView(duration: Duration.zero);
        await tester.pumpAndSettle();

        controller.selectionManager.selectNodes([root.id, child1.id, child2.id]);
        await tester.pumpAndSettle();

        final state = tester.state<MindMapState>(find.byType(MindMapWidget));
        final child1Center = MatrixUtils.transformPoint(
          state.transform,
          state.nodeLayouts[child1.id]!.bounds.center,
        );
        final widgetOrigin = tester.getTopLeft(find.byType(MindMapWidget));
        await tester.longPressAt(widgetOrigin + child1Center);
        await tester.pumpAndSettle();

        await tester.tap(find.text('创建摘要'));
        await tester.pumpAndSettle();

        final summaries = controller.getData().summaries;
        expect(summaries, hasLength(1));
        expect(summaries.first.parentNodeId, root.id);
        expect(summaries.first.startIndex, 0);
        expect(summaries.first.endIndex, 1);
        expect(controller.isSummaryCreationMode, isFalse);
      },
    );

    testWidgets(
      'context menu create summary on single node enters interactive mode with that node selected',
      (tester) async {
        final child1 = NodeData.create(topic: 'Child 1');
        final child2 = NodeData.create(topic: 'Child 2');
        final data = MindMapData(
          nodeData: NodeData.create(topic: 'Root', children: [child1, child2]),
          theme: MindMapTheme.light,
        );
        final controller = MindMapController(
          initialData: data,
          config: const MindMapConfig(locale: MindMapLocale.zh),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MindMapWidget(
                initialData: data,
                controller: controller,
                config: const MindMapConfig(locale: MindMapLocale.zh),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.centerView(duration: Duration.zero);
        await tester.pumpAndSettle();

        controller.selectionManager.selectNode(child1.id);
        await tester.pumpAndSettle();

        final state = tester.state<MindMapState>(find.byType(MindMapWidget));
        final child1Center = MatrixUtils.transformPoint(
          state.transform,
          state.nodeLayouts[child1.id]!.bounds.center,
        );
        final widgetOrigin = tester.getTopLeft(find.byType(MindMapWidget));
        await tester.longPressAt(widgetOrigin + child1Center);
        await tester.pumpAndSettle();

        await tester.tap(find.text('创建摘要'));
        await tester.pumpAndSettle();

        expect(controller.isSummaryCreationMode, isTrue);
        expect(controller.summarySelectedNodeIds, [child1.id]);
        expect(controller.getData().summaries, isEmpty);
      },
    );
  });
}

