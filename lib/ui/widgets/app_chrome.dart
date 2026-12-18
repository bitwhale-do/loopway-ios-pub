// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../../theme/loopway_theme.dart';

/// 圈途 v1.3 统一顶部横条：品牌 + 城市/标题 + 搜索 + 消息角标 + 积分 + 更多。
/// 供所有主页面套用，保证"分割统一"与页面上方不再空。
class AppTopBar extends StatelessWidget {
  const AppTopBar({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    this.iconColor = LoopwayColors.lime,
    this.unread = 0,
    this.points,
    this.onSearch,
    this.onMessages,
    this.onMore,
    this.onBrand,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Color iconColor;
  final int unread;
  final int? points;
  final VoidCallback? onSearch;
  final VoidCallback? onMessages;
  final VoidCallback? onMore;
  final VoidCallback? onBrand;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: LoopwayColors.page2,
        border: Border(bottom: BorderSide(color: LoopwayColors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: <Widget>[
            GestureDetector(
              onTap: onBrand,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(
                    colors: <Color>[LoopwayColors.lime, LoopwayColors.cyan],
                  ),
                ),
                child: const RunLoopGlyph(size: 22, color: LoopwayColors.page),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(icon, size: 14, color: iconColor),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: LoopwayColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                    ),
                ],
              ),
            ),
            if (onSearch != null)
              _iconBtn(Icons.search, onSearch!),
            if (onMessages != null)
              _iconBtn(
                Icons.notifications_none,
                onMessages!,
                badge: unread,
              ),
            if (points != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: LoopwayColors.lime.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: LoopwayColors.lime.withValues(alpha: 0.22),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.bolt, size: 11, color: LoopwayColors.lime),
                    const SizedBox(width: 3),
                    Text(
                      _formatPoints(points!),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: LoopwayColors.lime,
                      ),
                    ),
                  ],
                ),
              ),
            if (onMore != null) _iconBtn(Icons.more_horiz, onMore!),
          ],
        ),
      ),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap, {int badge = 0}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: LoopwayColors.line),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[
              Icon(icon, size: 17, color: LoopwayColors.muted),
              if (badge > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                    constraints: const BoxConstraints(minWidth: 15),
                    decoration: const BoxDecoration(
                      color: LoopwayColors.coral,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatPoints(int n) {
    if (n < 1000) return '$n';
    return '${(n / 1000).toStringAsFixed(n % 1000 == 0 ? 0 : 1)}k';
  }
}

/// 图标化板块标题：彩色徽章 + 标题 + 可选右侧动作。
class SectionTitle extends StatelessWidget {
  const SectionTitle({
    super.key,
    required this.title,
    required this.icon,
    this.color = LoopwayColors.violet,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: LoopwayColors.ink,
          ),
        ),
        if (trailing != null) ...<Widget>[const Spacer(), trailing!],
      ],
    );
  }
}

/// 玻璃卡片容器：统一背景 + 1px 描边 + 16px 圆角。
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
    this.borderColor = LoopwayColors.line,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: child,
    );
  }
}

/// 通用进度条。
class LoopwayProgress extends StatelessWidget {
  const LoopwayProgress({
    super.key,
    required this.value,
    this.height = 6,
    this.color = LoopwayColors.lime,
  });

  final double value;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: height,
        color: Colors.white.withValues(alpha: 0.09),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: (MediaQuery.sizeOf(context).width * v).clamp(0.0, 4000.0),
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(
                colors: <Color>[color, LoopwayColors.cyan],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 主色按钮（荧光绿→青渐变）。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[Icon(icon, size: 14, color: LoopwayColors.page), const SizedBox(width: 5)],
        Text(
          label,
          style: TextStyle(
            fontSize: compact ? 11 : 13,
            fontWeight: FontWeight.w800,
            color: LoopwayColors.page,
          ),
        ),
      ],
    );
    return SizedBox(
      width: expand ? double.infinity : null,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 7 : 11,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: const LinearGradient(
              colors: <Color>[LoopwayColors.lime, LoopwayColors.cyan],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 圈地矢量图标：荧光绿→青渐变圆底 + 黑色双 U 回环轨迹 + 两端圆点。
/// 对应效果图 v1.3 的 #i-runlogo，任意缩放都清晰。
class RunLoopGlyph extends StatelessWidget {
  const RunLoopGlyph({super.key, this.size = 34, this.color = LoopwayColors.page});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _RunLoopPainter(color: color),
    );
  }
}

class _RunLoopPainter extends CustomPainter {
  _RunLoopPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48;
    canvas.save();
    canvas.scale(s, s);

    final bg = Paint()
      ..shader = const LinearGradient(
        colors: <Color>[Color(0xFFc9ff5c), Color(0xFF8bf07a), Color(0xFF3de3c0)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(const Rect.fromLTWH(0, 0, 48, 48));
    canvas.drawCircle(const Offset(24, 24), 23, bg);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // 双 U 回环：左上圆点竖线下行 → 下半环 → 上行 → 上半环 → 右下竖线
    final path = Path()
      ..moveTo(17.5, 16.5)
      ..lineTo(17.5, 27)
      ..arcToPoint(const Offset(26.7, 27), radius: const Radius.circular(4.6), clockwise: false)
      ..lineTo(26.7, 21)
      ..arcToPoint(const Offset(35.9, 21), radius: const Radius.circular(4.6), clockwise: false)
      ..lineTo(35.9, 31);
    canvas.drawPath(path, stroke);
    final dot = Paint()..color = color;
    canvas.drawCircle(const Offset(17.5, 15.6), 1.7, dot);
    canvas.drawCircle(const Offset(36, 31.4), 1.9, dot);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RunLoopPainter oldDelegate) => oldDelegate.color != color;
}
