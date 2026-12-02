import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate/data/adapters/simple_mind_map_adapter.dart';
import 'package:slate/data/storage/local_file_repository.dart';

void main() {
  const adapter = SimpleMindMapAdapter();

  group('SimpleMindMapAdapter.canParse', () {
    test('detects full-config shape with root wrapper', () {
      final raw = <String, dynamic>{
        'root': <String, dynamic>{
          'data': <String, dynamic>{'text': '计算机网络'},
          'children': <dynamic>[],
        },
        'layout': 'logicalStructure',
      };
      expect(adapter.canParse(raw), isTrue);
    });

    test('detects pure-tree shape without root wrapper', () {
      final raw = <String, dynamic>{
        'data': <String, dynamic>{'text': '操作系统'},
        'children': <dynamic>[],
      };
      expect(adapter.canParse(raw), isTrue);
    });

    test('rejects Slate native mindmap envelope and mind_map_flutter JSON', () {
      expect(
        adapter.canParse(<String, dynamic>{
          'format': 'slate-mindmap',
          'payload': <String, dynamic>{},
        }),
        isFalse,
      );
      expect(
        adapter.canParse(<String, dynamic>{
          'nodeData': <String, dynamic>{'id': 'root', 'topic': '主题'},
        }),
        isFalse,
      );
    });
  });

  group('SimpleMindMapAdapter.importToNative', () {
    test('maps full-config tree, strips HTML rich text, and preserves metadata',
        () {
      final smm = <String, dynamic>{
        'layout': 'mindMap',
        'root': <String, dynamic>{
          'data': <String, dynamic>{
            'uid': 'root-1',
            'text': '<p><strong>编译原理</strong></p>',
            'richText': true,
            'fillColor': '#DBEAFE',
            'color': '#1D4ED8',
            'fontSize': 18,
            'fontWeight': 'bold',
            'icon': <String>['📚'],
            'hyperlink': 'https://example.com/compiler',
          },
          'children': <dynamic>[
            <String, dynamic>{
              'data': <String, dynamic>{
                'uid': 'child-1',
                'text': '词法分析',
                'expand': false,
                'tag': <String>['重点', '第一章'],
              },
              'children': <dynamic>[],
            },
          ],
        },
      };

      final result = adapter.importToNative(smm);
      final root = result.data['nodeData'] as Map<String, dynamic>;

      expect(root['id'], 'root-1');
      expect(root['topic'], '编译原理');
      expect(root['hyperLink'], 'https://example.com/compiler');
      expect(root['icons'], <String>['📚']);
      expect((root['style'] as Map<String, dynamic>)['background'], '#DBEAFE');
      expect((root['style'] as Map<String, dynamic>)['fontSize'], 18.0);

      final children = root['children'] as List<dynamic>;
      expect(children.length, 1);
      final firstChild = children.first as Map<String, dynamic>;
      expect(firstChild['topic'], '词法分析');
      expect(firstChild['expanded'], isFalse);
      expect((firstChild['tags'] as List<dynamic>).length, 2);

      // Should record layout & rich-text downgrade warnings.
      expect(result.report.hasWarnings, isTrue);
      expect(result.report.warnings.length, greaterThanOrEqualTo(2));
    });
  });

  group('SimpleMindMapAdapter.exportFromNative', () {
    test('exports native mindmap JSON back to SimpleMindMap root structure',
        () {
      final native = <String, dynamic>{
        'nodeData': <String, dynamic>{
          'id': 'n1',
          'topic': '算法导论',
          'expanded': true,
          'hyperLink': 'https://example.com/algo',
          'icons': <String>['🎯'],
          'style': <String, dynamic>{
            'background': '#DCFCE7',
            'color': '#047857',
            'fontSize': 16,
          },
          'children': <dynamic>[
            <String, dynamic>{
              'id': 'n2',
              'topic': '动态规划',
              'children': <dynamic>[],
            },
          ],
        },
        'arrows': <dynamic>[
          <String, dynamic>{'id': 'a1'},
        ],
      };

      final exported = adapter.exportFromNative(native);
      final smmRoot = exported.data['root'] as Map<String, dynamic>;
      final rootData = smmRoot['data'] as Map<String, dynamic>;

      expect(rootData['uid'], 'n1');
      expect(rootData['text'], '算法导论');
      expect(rootData['hyperlink'], 'https://example.com/algo');
      expect(rootData['fillColor'], '#DCFCE7');
      expect(rootData['icon'], <String>['🎯']);
      expect((smmRoot['children'] as List<dynamic>).length, 1);
      expect(exported.report.hasWarnings, isTrue);

      // Verify LocalFileRepository helper produces parseable SMM JSON.
      const repo = LocalFileRepository();
      final smmText = repo.convertNativeToSimpleMindMap(jsonEncode(native));
      final reparsed = jsonDecode(smmText.data) as Map<String, dynamic>;
      expect(adapter.canParse(reparsed), isTrue);
    });
  });
}
