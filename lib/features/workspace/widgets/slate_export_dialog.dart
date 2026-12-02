import 'package:material_ui/material_ui.dart';

import '../../../core/models/document_type.dart';
import '../../../core/theme/slate_motion.dart';
import '../../../core/widgets/m3e_connected_button_group.dart';

/// Supported document export formats in [SlateExportDialog].
enum SlateExportFormat {
  png(
    label: 'PNG 图片',
    description: '位图格式，适合分享、插入文档和演示',
    icon: Icons.image_outlined,
  ),
  svg(
    label: 'SVG 矢量图',
    description: '矢量无损格式，任意缩放不失真',
    icon: Icons.polyline_outlined,
  ),
  simpleMindMap(
    label: 'SimpleMindMap (.smm)',
    description: '可导入 SimpleMindMap 继续编辑',
    icon: Icons.swap_horiz_rounded,
  );

  const SlateExportFormat({
    required this.label,
    required this.description,
    required this.icon,
  });

  final String label;
  final String description;
  final IconData icon;
}

/// Semantic quality presets for PNG export.
enum SlatePngQuality {
  standard(
    pixelRatio: 1.0,
    label: '标准',
    scaleTag: '1x',
    description: '体积小，适合快速预览',
  ),
  hd(
    pixelRatio: 2.0,
    label: '高清',
    scaleTag: '2x',
    description: '推荐，兼顾清晰度与文件体积',
  ),
  ultraHd(
    pixelRatio: 3.0,
    label: '超清',
    scaleTag: '3x',
    description: '细节更锐利，适合大图缩放或打印',
  );

  const SlatePngQuality({
    required this.pixelRatio,
    required this.label,
    required this.scaleTag,
    required this.description,
  });

  final double pixelRatio;
  final String label;
  final String scaleTag;
  final String description;
}

/// Confirmed export selection returned by [SlateExportDialog].
@immutable
class SlateExportRequest {
  const SlateExportRequest({
    required this.format,
    this.quality = SlatePngQuality.hd,
  });

  final SlateExportFormat format;
  final SlatePngQuality quality;
}

/// Unified M3E export dialog for selecting output format and PNG quality preset.
class SlateExportDialog extends StatefulWidget {
  const SlateExportDialog({
    super.key,
    required this.documentType,
    required this.documentTitle,
    this.initialFormat = SlateExportFormat.png,
    this.initialQuality = SlatePngQuality.hd,
  });

  final DocumentType documentType;
  final String documentTitle;
  final SlateExportFormat initialFormat;
  final SlatePngQuality initialQuality;

  static Future<SlateExportRequest?> show(
    BuildContext context, {
    required DocumentType documentType,
    required String documentTitle,
    SlateExportFormat initialFormat = SlateExportFormat.png,
    SlatePngQuality initialQuality = SlatePngQuality.hd,
  }) {
    return showDialog<SlateExportRequest>(
      context: context,
      builder: (_) => SlateExportDialog(
        documentType: documentType,
        documentTitle: documentTitle,
        initialFormat: initialFormat,
        initialQuality: initialQuality,
      ),
    );
  }

  @override
  State<SlateExportDialog> createState() => _SlateExportDialogState();
}

class _SlateExportDialogState extends State<SlateExportDialog> {
  late List<SlateExportFormat> _availableFormats;
  late SlateExportFormat _selectedFormat;
  late SlatePngQuality _selectedQuality;

  @override
  void initState() {
    super.initState();
    _availableFormats = switch (widget.documentType) {
      DocumentType.whiteboard => const <SlateExportFormat>[
          SlateExportFormat.png,
          SlateExportFormat.svg,
        ],
      DocumentType.mindmap => const <SlateExportFormat>[
          SlateExportFormat.png,
          SlateExportFormat.simpleMindMap,
        ],
    };
    _selectedFormat = _availableFormats.contains(widget.initialFormat)
        ? widget.initialFormat
        : _availableFormats.first;
    _selectedQuality = widget.initialQuality;
  }

  void _confirm() {
    Navigator.of(context).pop(
      SlateExportRequest(
        format: _selectedFormat,
        quality: _selectedQuality,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final helperStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    return AlertDialog(
      title: const Text('导出文档'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 360, maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '当前文档：${widget.documentTitle}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: helperStyle,
            ),
            const SizedBox(height: 18),
            Text('导出格式', style: labelStyle),
            const SizedBox(height: 8),
            M3EConnectedButtonGroup<SlateExportFormat>(
              height: 36,
              selectedValue: _selectedFormat,
              onSelected: (value) => setState(() => _selectedFormat = value),
              items: _availableFormats
                  .map(
                    (format) => M3EConnectedButtonItem<SlateExportFormat>(
                      value: format,
                      label: format.label,
                      icon: format.icon,
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 8),
            Text(_selectedFormat.description, style: helperStyle),
            AnimatedSize(
              duration: SlateMotion.resolveDuration(
                context,
                duration: SlateMotion.panelDuration,
              ),
              curve: SlateMotion.spatialDefaultCurve,
              alignment: Alignment.topCenter,
              child: _selectedFormat == SlateExportFormat.png
                  ? Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('清晰度', style: labelStyle),
                          const SizedBox(height: 8),
                          M3EConnectedButtonGroup<SlatePngQuality>(
                            height: 36,
                            selectedValue: _selectedQuality,
                            onSelected: (value) =>
                                setState(() => _selectedQuality = value),
                            items: SlatePngQuality.values
                                .map(
                                  (quality) =>
                                      M3EConnectedButtonItem<SlatePngQuality>(
                                    value: quality,
                                    label: quality.label,
                                    tooltip:
                                        '${quality.label}（${quality.scaleTag}）',
                                  ),
                                )
                                .toList(growable: false),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${_selectedQuality.label}（${_selectedQuality.scaleTag}）· ${_selectedQuality.description}',
                            style: helperStyle,
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('导出'),
        ),
      ],
    );
  }
}
