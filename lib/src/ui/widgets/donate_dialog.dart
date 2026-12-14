import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../screens/settings/settings_shared_widgets.dart';

/// Animated donation dialog displaying a warm thank-you animation on open and
/// comparing Ko-fi (one-time tips) and Liberapay (recurring open-source support)
/// with their supported payment methods.
class DonateDialog extends StatefulWidget {
  const DonateDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const DonateDialog(),
    );
  }

  @override
  State<DonateDialog> createState() => _DonateDialogState();
}

class _DonateDialogState extends State<DonateDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  late final Animation<double> _heartScale = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.55, curve: Curves.elasticOut),
  );

  late final Animation<double> _sparkleProgress = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.05, 0.85, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _headerFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.15, 0.55, curve: Curves.easeOut),
  );

  late final Animation<double> _kofiReveal = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.30, 0.75, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _liberapayReveal = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.45, 0.90, curve: Curves.easeOutCubic),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildAnimatedReveal({
    required Animation<double> animation,
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, childWidget) {
        final t = animation.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 14),
            child: childWidget,
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildPlatformCard({
    required BuildContext context,
    required Key cardKey,
    required AppLocalizations l10n,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String badge,
    required String description,
    required String paymentMethods,
    required String url,
  }) {
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: accentColor.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: cardKey,
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          Navigator.of(context).pop();
          await openExternalUrl(context, l10n, url);
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.30),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: accentColor, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accentColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: accentColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: accentColor,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                description,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.credit_card_rounded,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${l10n.donatePaymentMethodsLabel}: $paymentMethods',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    const heartColor = Colors.pinkAccent;
    const kofiColor = Color(0xFFFF5E5B);
    final liberapayColor = Colors.amber.shade800;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Animated thank-you hero heart + sparkle burst on open
              SizedBox(
                width: 96,
                height: 76,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    return CustomPaint(
                      painter: _SparkleBurstPainter(
                        progress: _sparkleProgress.value,
                        primaryColor: heartColor,
                        secondaryColor: cs.primary,
                        accentColor: liberapayColor,
                      ),
                      child: Center(
                        child: Transform.scale(
                          scale: _heartScale.value.clamp(0.0, 1.25),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: heartColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: heartColor,
                      size: 30,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildAnimatedReveal(
                animation: _headerFade,
                child: Column(
                  children: [
                    Text(
                      l10n.donateDialogThanksTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.donateDialogThanksMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _buildAnimatedReveal(
                animation: _kofiReveal,
                child: _buildPlatformCard(
                  context: context,
                  cardKey: const ValueKey('donate_kofi_card'),
                  l10n: l10n,
                  icon: Icons.coffee_rounded,
                  accentColor: kofiColor,
                  title: 'Ko-fi',
                  badge: l10n.donateKofiBadge,
                  description: l10n.donateKofiDescription,
                  paymentMethods: l10n.donateKofiPayments,
                  url: settingsKofiUrl,
                ),
              ),
              const SizedBox(height: 12),
              _buildAnimatedReveal(
                animation: _liberapayReveal,
                child: _buildPlatformCard(
                  context: context,
                  cardKey: const ValueKey('donate_liberapay_card'),
                  l10n: l10n,
                  icon: Icons.volunteer_activism_outlined,
                  accentColor: liberapayColor,
                  title: 'Liberapay',
                  badge: l10n.donateLiberapayBadge,
                  description: l10n.donateLiberapayDescription,
                  paymentMethods: l10n.donateLiberapayPayments,
                  url: settingsLiberapayUrl,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('donate_dialog_close_button'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SparkleBurstPainter extends CustomPainter {
  _SparkleBurstPainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
    required this.accentColor,
  });

  final double progress;
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final opacity = (1.0 - progress).clamp(0.0, 1.0);
    final colors = [primaryColor, secondaryColor, accentColor];
    const count = 10;

    for (var i = 0; i < count; i++) {
      final angle = (2 * math.pi / count) * i - (math.pi / 2);
      const minRadius = 22.0;
      final maxRadius = (i.isEven ? 44.0 : 36.0);
      final radius = minRadius + (maxRadius - minRadius) * progress;
      final pos = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      final dotRadius = (i.isEven ? 3.2 : 2.3) * (1.0 - progress * 0.45);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: opacity * 0.85)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(pos, dotRadius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkleBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
