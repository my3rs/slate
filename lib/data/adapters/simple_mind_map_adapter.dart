import 'mindmap_format_adapter.dart';

/// Bidirectional adapter between SimpleMindMap (`.smm` / `.json`) and
/// Slate's native `mind_map_flutter` JSON representation.
///
/// Supports both SimpleMindMap export shapes:
/// 1. Full config shape: `{ "root": { "data": {...}, "children": [...] }, "layout": ..., "theme": ... }`
/// 2. Pure tree shape: `{ "data": { "text": "...", ... }, "children": [...] }`
class SimpleMindMapAdapter implements MindMapFormatAdapter {
  const SimpleMindMapAdapter();

  static final RegExp _htmlTagPattern = RegExp(r'<[^>]+>');
  static final RegExp _multiSpacePattern = RegExp(r'\s+');

  @override
  String get formatId => 'simple-mind-map';

  @override
  List<String> get supportedExtensions => const <String>['.smm', '.json'];

  @override
  bool canParse(Map<String, dynamic> rawJson) {
    // Reject Slate's own envelope or raw mind_map_flutter payloads.
    if (rawJson['format'] == 'slate-mindmap' ||
        rawJson.containsKey('nodeData')) {
      return false;
    }

    final root = rawJson['root'];
    if (root is Map<String, dynamic> && root['data'] is Map<String, dynamic>) {
      return true;
    }

    final data = rawJson['data'];
    if (data is Map<String, dynamic> && data.containsKey('text')) {
      return true;
    }

    return false;
  }

  @override
  MindMapConversionResult<Map<String, dynamic>> importToNative(
    Map<String, dynamic> externalJson,
  ) {
    final warnings = <String>[];
    final bool hasFullConfig = externalJson['root'] is Map<String, dynamic>;
    final Map<String, dynamic> rootSource = hasFullConfig
        ? externalJson['root'] as Map<String, dynamic>
        : externalJson;

    if (hasFullConfig && externalJson['layout'] != null) {
      warnings.add('已忽略 SimpleMindMap 专属布局配置（${externalJson['layout']}），将使用 Slate 默认导图布局');
    }

    int seq = 0;
    bool warnedRichText = false;
    bool warnedFormula = false;
    bool warnedSummary = false;

    Map<String, dynamic> convertNode(Map<String, dynamic> smmNode) {
      seq += 1;
      final data = (smmNode['data'] is Map<String, dynamic>)
          ? smmNode['data'] as Map<String, dynamic>
          : const <String, dynamic>{};

      final rawText = (data['text'] ?? '未命名节点').toString();
      final isRichText =
          data['richText'] == true || _htmlTagPattern.hasMatch(rawText);
      final topic = isRichText ? _stripHtml(rawText) : rawText;
      if (isRichText && !warnedRichText) {
        warnedRichText = true;
        warnings.add('部分节点包含富文本 HTML 标签，已自动提取纯文本内容');
      }

      if (data['formula'] != null && !warnedFormula) {
        warnedFormula = true;
        warnings.add('检测到数学公式字段，已保留原始文本内容');
      }

      if (data['generalization'] != null && !warnedSummary) {
        warnedSummary = true;
        warnings.add('部分节点包含 SimpleMindMap 概要字段，请导入后按需使用 Slate 概要功能补充');
      }

      final id = (data['uid'] is String && (data['uid'] as String).isNotEmpty)
          ? data['uid'] as String
          : 'smm_node_$seq';

      final node = <String, dynamic>{
        'id': id,
        'topic': topic.isEmpty ? '未命名节点' : topic,
        'expanded': data['expand'] != false,
      };

      // Hyperlink
      final hyperlink = data['hyperlink'];
      if (hyperlink is String && hyperlink.trim().isNotEmpty) {
        node['hyperLink'] = hyperlink.trim();
      }

      // Icons
      final rawIcons = data['icon'] ?? data['icons'];
      if (rawIcons is List) {
        final icons = rawIcons
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        if (icons.isNotEmpty) {
          node['icons'] = icons;
        }
      }

      // Tags (preserved for metadata / future tag rendering)
      final rawTags = data['tag'];
      if (rawTags is List && rawTags.isNotEmpty) {
        node['tags'] = rawTags.map((e) {
          if (e is Map<String, dynamic>) {
            return <String, dynamic>{'text': (e['text'] ?? '').toString()};
          }
          return <String, dynamic>{'text': e.toString()};
        }).toList();
      }

      // Visual style subset
      final style = <String, dynamic>{};
      if (data['color'] is String && (data['color'] as String).isNotEmpty) {
        style['color'] = data['color'];
      }
      if (data['fillColor'] is String &&
          (data['fillColor'] as String).isNotEmpty) {
        style['background'] = data['fillColor'];
      }
      if (data['fontSize'] is num) {
        style['fontSize'] = (data['fontSize'] as num).toDouble();
      }
      if (data['fontWeight'] is String) {
        style['fontWeight'] = data['fontWeight'];
      }
      if (style.isNotEmpty) {
        node['style'] = style;
      }

      // Children recursion
      final rawChildren = smmNode['children'];
      final children = <Map<String, dynamic>>[];
      if (rawChildren is List) {
        for (final child in rawChildren) {
          if (child is Map<String, dynamic>) {
            children.add(convertNode(child));
          }
        }
      }
      node['children'] = children;
      return node;
    }

    final nativeMap = <String, dynamic>{
      'nodeData': convertNode(rootSource),
      'arrows': <dynamic>[],
      'summaries': <dynamic>[],
    };

    return MindMapConversionResult<Map<String, dynamic>>(
      data: nativeMap,
      report: ConversionReport(warnings: warnings),
    );
  }

  @override
  MindMapConversionResult<Map<String, dynamic>> exportFromNative(
    Map<String, dynamic> nativeJson,
  ) {
    final warnings = <String>[];
    final rootNode = nativeJson['nodeData'];
    if (rootNode is! Map<String, dynamic>) {
      return MindMapConversionResult<Map<String, dynamic>>(
        data: <String, dynamic>{
          'root': <String, dynamic>{
            'data': <String, dynamic>{'text': '空白导图'},
            'children': <dynamic>[],
          },
          'layout': 'logicalStructure',
          'theme': <String, dynamic>{
            'template': 'default',
            'config': <String, dynamic>{},
          },
        },
        report: const ConversionReport(
          warnings: <String>['源导图缺少 nodeData 根节点，已导出为空白结构'],
        ),
      );
    }

    Map<String, dynamic> toSmmNode(Map<String, dynamic> node) {
      final data = <String, dynamic>{
        'text': (node['topic'] ?? '未命名节点').toString(),
        'expand': node['expanded'] != false,
      };
      if (node['id'] is String && (node['id'] as String).isNotEmpty) {
        data['uid'] = node['id'];
      }
      if (node['hyperLink'] is String &&
          (node['hyperLink'] as String).isNotEmpty) {
        data['hyperlink'] = node['hyperLink'];
      }
      if (node['icons'] is List && (node['icons'] as List).isNotEmpty) {
        data['icon'] = List<String>.from(
          (node['icons'] as List).map((e) => e.toString()),
        );
      }
      if (node['tags'] is List && (node['tags'] as List).isNotEmpty) {
        data['tag'] = (node['tags'] as List).map((e) {
          if (e is Map<String, dynamic>) return (e['text'] ?? '').toString();
          return e.toString();
        }).toList();
      }
      if (node['style'] is Map<String, dynamic>) {
        final style = node['style'] as Map<String, dynamic>;
        if (style['color'] != null) data['color'] = style['color'];
        if (style['background'] != null) data['fillColor'] = style['background'];
        if (style['fontSize'] != null) data['fontSize'] = style['fontSize'];
        if (style['fontWeight'] != null) {
          data['fontWeight'] = style['fontWeight'];
        }
      }

      final rawChildren = node['children'];
      final children = <Map<String, dynamic>>[];
      if (rawChildren is List) {
        for (final child in rawChildren) {
          if (child is Map<String, dynamic>) {
            children.add(toSmmNode(child));
          }
        }
      }
      return <String, dynamic>{
        'data': data,
        'children': children,
      };
    }

    final arrows = nativeJson['arrows'];
    if (arrows is List && arrows.isNotEmpty) {
      warnings.add('跨分支关联箭头暂未映射到 SimpleMindMap 关联线格式');
    }

    final smmPayload = <String, dynamic>{
      'root': toSmmNode(rootNode),
      'layout': 'logicalStructure',
      'theme': <String, dynamic>{
        'template': 'default',
        'config': <String, dynamic>{},
      },
      'view': null,
    };

    return MindMapConversionResult<Map<String, dynamic>>(
      data: smmPayload,
      report: ConversionReport(warnings: warnings),
    );
  }

  String _stripHtml(String input) {
    return input
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(_htmlTagPattern, '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(_multiSpacePattern, ' ')
        .trim();
  }
}
