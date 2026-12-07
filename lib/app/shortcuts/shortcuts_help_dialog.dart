import 'package:material_ui/material_ui.dart';

import '../../core/utils/platform_utils.dart';

/// M3E keyboard shortcuts cheat-sheet using tonal grouping and spacing (no dividers or borders).
class ShortcutsHelpDialog extends StatelessWidget {
  const ShortcutsHelpDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ShortcutsHelpDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mod = PlatformUtils.primaryModifierLabel;

    return AlertDialog(
      title: const Text('快捷键'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _ShortcutSection(
                      title: '文件与标签页',
                      items: <(String, String)>[
                        ('$mod+N', '新建白板'),
                        ('$mod+⇧+N', '新建导图'),
                        ('$mod+O', '打开文件'),
                        ('$mod+S / $mod+⇧+S', '保存 / 另存为'),
                        ('$mod+W', '关闭标签页'),
                        ('$mod+Tab / $mod+1~9', '切换标签页'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _ShortcutSection(
                      title: '视图与界面',
                      items: <(String, String)>[
                        ('$mod+\\', '侧边栏'),
                        ('$mod+0', '重置缩放'),
                        ('$mod+⇧+1', '适应画布'),
                        ('$mod+, / $mod+/', '设置 / 快捷键'),
                        ('Esc', '退出演示'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _ShortcutSection(
                      title: '白板工具',
                      items: <(String, String)>[
                        const ('V / H', '选择 / 平移'),
                        const ('按住 Space', '临时平移画布'),
                        const ('R / E / D / F', '矩形 / 椭圆 / 菱形 / 画框'),
                        const ('L / A / P / T', '直线 / 箭头 / 画笔 / 文本'),
                        const ('9 / K', '插入图片 / 激光笔'),
                        ('$mod+V', '粘贴图片 / 元素'),
                        ('$mod+G / $mod+⇧+G', '编组 / 取消编组'),
                        ('$mod+[ / $mod+]', '下移 / 上移图层'),
                        ('$mod+D / $mod+⇧+L', '复制副本 / 锁定解锁'),
                        ('$mod+K / Delete', '超链接 / 删除选中'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _ShortcutSection(
                      title: '思维导图',
                      items: <(String, String)>[
                        ('Tab', '子节点'),
                        ('Enter', '同级节点'),
                        ('双击 / Space', '编辑文本'),
                        ('⇧+Enter', '编辑时换行'),
                        ('方向键', '切换节点'),
                        ('$mod+⇧+F', '聚焦模式'),
                        ('$mod+L', '激光笔'),
                        ('$mod+Z / $mod+⇧+Z', '撤销 / 重做'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

class _ShortcutSection extends StatelessWidget {
  const _ShortcutSection({
    required this.title,
    required this.items,
  });

  final String title;
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colorScheme.primary,
                ),
          ),
          const SizedBox(height: 8),
          for (final (keys, desc) in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      desc,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      keys,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
