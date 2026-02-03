import 'package:flutter/material.dart';
import 'landing_theme.dart';
import 'dart:math' as math;

class LandingAssets {
  static const heroCooking = 'assets/landing/hero-cooking.jpg';
  static const heroDessert = 'assets/landing/hero-dessert.jpg';
  static const heroDelivery = 'assets/landing/hero-delivery.jpg';
  static const heroContinental = 'assets/landing/hero-continental.jpg';

  static const logoMark = 'assets/brand/nutricore_mark.png';
  static const logoFull = 'assets/brand/nutricore_logo.png';
}

class HeroSection extends StatelessWidget {
  final VoidCallback? onGetStarted;
  final VoidCallback? onHowItWorks;

  const HeroSection({super.key, this.onGetStarted, this.onHowItWorks});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final isMobile = w < 720;

        // Responsive typography
        final headlineSize = w >= 1100 ? 64.0 : (w >= 900 ? 56.0 : 44.0);
        final subHeadlineSize = w >= 1100 ? 22.0 : 18.0;

        final imageSize = w >= 1200 ? 220.0 : 180.0;
        final sidePad = w >= 1200 ? 56.0 : 20.0;

        Widget centerContent() {
          return ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _KickerPill(),
                const SizedBox(height: 22),

                // Headline
                Text(
                  'Personalized Nutrition.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: headlineSize,
                    height: 1.02,
                    fontWeight: FontWeight.w800,
                    color: LandingTheme.text,
                    letterSpacing: -0.8,
                  ),
                ),
                Text(
                  'Delivered Daily.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: headlineSize,
                    height: 1.02,
                    fontWeight: FontWeight.w800,
                    color: LandingTheme.brand,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  'Designed for your body, your lifestyle, and your goals.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: subHeadlineSize,
                    color: LandingTheme.muted,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Not a generic diet. Not a crash plan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: LandingTheme.muted),
                ),
                const SizedBox(height: 18),

                // Bold line with green highlight
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 16,
                      color: LandingTheme.text,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                    ),
                    children: const [
                      TextSpan(
                        text:
                            'A scientifically structured, fully customized meal program made just for you — ',
                      ),
                      TextSpan(
                        text: 'cooked fresh and delivered to your doorstep.',
                        style: TextStyle(color: LandingTheme.brand),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 18),

                // Chips
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: const [
                    _GoalChip('Weight Loss', selected: true),
                    _GoalChip('Fat Loss'),
                    _GoalChip('Muscle Preservation', selected: true),
                    _GoalChip('Lifestyle & Metabolic Reset'),
                  ],
                ),

                const SizedBox(height: 24),

                // CTAs
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    _PrimaryButton(
                      label: 'Get Started',
                      onPressed: onGetStarted,
                    ),
                    _SecondaryButton(
                      label: 'How It Works',
                      onPressed: onHowItWorks,
                    ),
                  ],
                ),

                const SizedBox(height: 28),

                // Stats
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    _Stat(number: '1000+', label: 'Happy Clients'),
                    SizedBox(width: 22),
                    SizedBox(
                      height: 32,
                      child: VerticalDivider(
                        thickness: 1,
                        color: LandingTheme.outline,
                      ),
                    ),
                    SizedBox(width: 22),
                    _Stat(number: '7+', label: 'Years Experience'),
                  ],
                ),

                const SizedBox(height: 30),
                Icon(Icons.mouse, color: LandingTheme.outline, size: 26),
              ],
            ),
          );
        }

        if (isMobile) {
          // Mobile: keep it clean and avoid overlapping floating images
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              children: [
                const SizedBox(height: 10),
                _HeroBackground(child: centerContent()),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  runSpacing: 14,
                  children: const [
                    LandingImageCard(
                      assetPath: 'assets/landing/hero-cooking.jpg',
                    ),
                    LandingImageCard(
                      assetPath: 'assets/landing/hero-continental.jpg',
                    ),
                    LandingImageCard(
                      assetPath: 'assets/landing/hero-dessert.jpg',
                    ),
                    LandingImageCard(
                      assetPath: 'assets/landing/hero-delivery.jpg',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
            ),
          );
        }

        // Desktop/Web: floating images around centered content (Lovable style)
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 26),
          child: SizedBox(
            height: 760,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _HeroBackground(child: Center(child: centerContent())),
                ),

                // Floating images (fixed paths + gentle floating)
                Positioned(
                  left: sidePad,
                  top: 34,
                  child: Floating(
                    phase: 0,
                    child: LandingImageCard(
                      assetPath: LandingAssets.heroCooking,
                    ),
                  ),
                ),
                Positioned(
                  right: sidePad,
                  top: 34,
                  child: Floating(
                    phase: math.pi / 2,
                    child: LandingImageCard(
                      assetPath: LandingAssets.heroDessert,
                    ),
                  ),
                ),
                Positioned(
                  left: sidePad,
                  bottom: 110,
                  child: Floating(
                    phase: math.pi,
                    child: LandingImageCard(
                      assetPath: LandingAssets.heroContinental,
                    ),
                  ),
                ),
                Positioned(
                  right: sidePad,
                  bottom: 110,
                  child: Floating(
                    phase: 3 * math.pi / 2,
                    child: LandingImageCard(
                      assetPath: LandingAssets.heroDelivery,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeroBackground extends StatelessWidget {
  final Widget child;
  const _HeroBackground({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: LandingTheme.bg,
      child: Stack(
        children: [
          // Soft glow like Lovable background
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.8, -0.6),
                  radius: 1.3,
                  colors: [
                    LandingTheme.brand.withOpacity(0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _KickerPill extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: LandingTheme.brandSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: LandingTheme.brand.withOpacity(0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: LandingTheme.brand,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Science-backed nutrition',
            style: TextStyle(
              color: LandingTheme.brand,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalChip extends StatelessWidget {
  final String label;
  final bool selected;
  const _GoalChip(this.label, {this.selected = false});

  @override
  Widget build(BuildContext context) {
    final bg = selected ? LandingTheme.brandSoft : Colors.transparent;
    final border = selected
        ? LandingTheme.brand.withOpacity(0.25)
        : LandingTheme.outline.withOpacity(0.9);

    final textColor = selected ? LandingTheme.brand : LandingTheme.text;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const _PrimaryButton({required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: LandingTheme.brand,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            const Icon(Icons.arrow_forward, size: 18),
          ],
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const _SecondaryButton({required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: LandingTheme.text,
          side: BorderSide(color: LandingTheme.outline.withOpacity(0.9)),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          backgroundColor: Colors.transparent,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            const Icon(Icons.keyboard_arrow_down, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String number;
  final String label;

  const _Stat({required this.number, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          number,
          style: const TextStyle(
            color: LandingTheme.brand,
            fontSize: 32,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: LandingTheme.muted)),
      ],
    );
  }
}

class LandingImageCard extends StatelessWidget {
  final String assetPath;
  const LandingImageCard({super.key, required this.assetPath});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      height: 170,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: LandingTheme.surface,
        borderRadius: BorderRadius.circular(22),
        boxShadow: LandingTheme.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            color: LandingTheme.brandSoft,
            alignment: Alignment.center,
            child: const Icon(Icons.image, size: 34, color: LandingTheme.brand),
          ),
        ),
      ),
    );
  }
}

class Floating extends StatefulWidget {
  final Widget child;
  final double amplitude; // pixels up/down
  final Duration period;
  final double phase; // radians

  const Floating({
    super.key,
    required this.child,
    this.amplitude = 8,
    this.period = const Duration(seconds: 5),
    this.phase = 0,
  });

  @override
  State<Floating> createState() => _FloatingState();
}

class _FloatingState extends State<Floating>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = (_c.value * 2 * math.pi) + widget.phase;
        final dy = math.sin(t) * widget.amplitude;
        return Transform.translate(offset: Offset(0, dy), child: child);
      },
    );
  }
}
