import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// Shared tonal surface for financial summaries.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Gradient? gradient;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 26,
    this.gradient,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(borderRadius),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: gradient),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: padding ?? const EdgeInsets.all(18),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Woven diamonds in Budget Boss blue and white.
class _Weave extends CustomPainter {
  const _Weave();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    for (var column = 0; column < 3; column++) {
      final center = Offset(
        size.width - 12 - column * 44,
        18 + (column.isOdd ? 28 : 0),
      );
      for (final radius in [36.0, 25.0, 14.0]) {
        paint.color = column == 1 && radius == 14
            ? const Color(0xFFFFFFFF)
            : const Color(0x506DC5FF);
        canvas.drawPath(
          Path()
            ..moveTo(center.dx, center.dy - radius)
            ..relativeLineTo(radius, radius)
            ..relativeLineTo(-radius, radius)
            ..relativeLineTo(-radius, -radius)
            ..close(),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Weave oldDelegate) => false;
}

class BalanceCard extends StatelessWidget {
  final double? balance;
  final double spending;
  final double income;
  final String balanceTitle;
  final String? balanceNote;
  final String? openingLabel;
  final double? openingBalance;
  final String? openingNote;
  final String? monthLabel;

  const BalanceCard({
    super.key,
    this.balance,
    required this.spending,
    required this.income,
    this.balanceTitle = 'Latest MoMo Balance',
    this.balanceNote,
    this.openingLabel,
    this.openingBalance,
    this.openingNote,
    this.monthLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: AppColors.heroGradient,
      ),
      child: CustomPaint(
        painter: const _Weave(),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 80),
                      child: Text(
                        balanceTitle,
                        style: const TextStyle(
                          color: Color(0xFFE6F1FF),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        balance != null
                            ? 'GH₵ ${balance!.toStringAsFixed(2)}'
                            : '---',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    if (balanceNote != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        balanceNote!,
                        style: const TextStyle(
                          color: Color(0xFFE2EFFF),
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (openingLabel != null) ...[
                      const SizedBox(height: 12),
                      const Divider(color: Color(0x55FFFFFF), height: 1),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: Text(
                            '$openingLabel${monthLabel == null ? '' : ' • $monthLabel'}',
                            style: const TextStyle(color: Color(0xFFE6F1FF), fontSize: 12),
                          )),
                          const SizedBox(width: 8),
                          Flexible(
                            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
                              child: Text(openingBalance == null ? 'Unknown' : 'GH₵ ${openingBalance!.toStringAsFixed(2)}',
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ),
                      if (openingNote != null)
                        Text(openingNote!, style: const TextStyle(color: Color(0xFFE2EFFF), fontSize: 11)),
                    ],
                  ],
                ),
              ),
              Row(
                children: [
                  _StatChip(
                    label: 'Income',
                    value: income,
                    icon: Icons.south_west_rounded,
                    color: const Color(0xFFFFFFFF),
                  ),
                  const SizedBox(width: 4),
                  _StatChip(
                    label: 'Spending',
                    value: spending,
                    icon: Icons.north_east_rounded,
                    color: const Color(0xFFCBDEFF),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final double value;
  final IconData icon;
  final Color color;

  const _StatChip({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    const outer = Radius.circular(22);
    const inner = Radius.circular(7);
    const ink = Color(0xFF082D71);
    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: icon == Icons.south_west_rounded
              ? const BorderRadius.horizontal(left: outer, right: inner)
              : const BorderRadius.horizontal(left: inner, right: outer),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: ink),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: const TextStyle(color: ink, fontSize: 12),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'GH₵${value.toStringAsFixed(0)}',
                style: const TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Animated budget progress bar
class BudgetProgressBar extends StatelessWidget {
  final double percent;
  final Color? color;
  final double height;

  const BudgetProgressBar({
    super.key,
    required this.percent,
    this.color,
    this.height = 8,
  });

  Color get _barColor {
    if (color != null) return color!;
    if (percent >= 1.0) return AppColors.danger;
    if (percent >= 0.9) return AppColors.warning;
    if (percent >= 0.8) return const Color(0xFFFF9800);
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    final target = percent.clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => LinearProgressIndicator(
        value: value,
        minHeight: height,
        borderRadius: BorderRadius.circular(height),
        color: _barColor,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        trackGap: 4,
        stopIndicatorRadius: 2,
      ),
    );
  }
}

/// Transaction list tile
class TransactionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final double amount;
  final bool isCredit;
  final IconData icon;
  final Color iconColor;
  final VoidCallback? onTap;

  const TransactionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.isCredit,
    required this.icon,
    required this.iconColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: isDark ? 0.2 : 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: iconColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .38,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${isCredit ? '+' : '-'} GH₵${amount.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: isCredit
                            ? Theme.of(context).colorScheme.credit
                            : Theme.of(context).colorScheme.debit,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Section header with optional action button
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionText;
  final VoidCallback? onAction;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionText,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (actionText != null)
            TextButton(
              onPressed: onAction,
              child: Text(actionText!, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// Empty state placeholder
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: const BorderRadius.all(Radius.elliptical(38, 28)),
              ),
              child: Icon(
                icon,
                size: 48,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Let forms and details scroll above the IME. Lists with their own viewport
/// keep their bounded height.
Future<void> showBossSheet({
  required BuildContext context,
  required WidgetBuilder builder,
  bool scrollable = true,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  clipBehavior: Clip.antiAlias,
  builder: (context) {
    final content = builder(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: scrollable ? SingleChildScrollView(child: content) : content,
      ),
    );
  },
);
