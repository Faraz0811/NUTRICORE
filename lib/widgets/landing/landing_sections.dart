import 'package:flutter/material.dart';
import 'landing_theme.dart';

class _SectionWrap extends StatelessWidget {
  final Widget child;
  const _SectionWrap({required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 56),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: child,
        ),
      ),
    );
  }
}

class _Kicker extends StatelessWidget {
  final String text;
  const _Kicker(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: LandingTheme.brand,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _Title extends StatelessWidget {
  final String normal;
  final String highlight;
  final String suffix;

  const _Title({
    required this.normal,
    required this.highlight,
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: const TextStyle(
          fontSize: 44,
          height: 1.1,
          fontWeight: FontWeight.w900,
          color: LandingTheme.text,
        ),
        children: [
          TextSpan(text: normal),
          TextSpan(
            text: highlight,
            style: const TextStyle(color: LandingTheme.brand),
          ),
          TextSpan(text: suffix),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _Card extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;

  const _Card({required this.icon, required this.title, required this.desc});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 320,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: LandingTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LandingTheme.outline.withOpacity(0.6)),
        boxShadow: LandingTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: LandingTheme.brand),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: LandingTheme.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(desc, style: const TextStyle(color: LandingTheme.muted)),
        ],
      ),
    );
  }
}

class TrustedSection extends StatelessWidget {
  const TrustedSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Trusted & Proven'),
          SizedBox(height: 14),
          Text(
            'Real food. Real results. Sustainable change.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.science,
                title: 'Science-backed structure',
                desc: 'Macros and calories set around your goals—no guessing.',
              ),
              _Card(
                icon: Icons.restaurant,
                title: 'Chef-prepared meals',
                desc:
                    'Fresh cooking, consistent portions, and real ingredients.',
              ),
              _Card(
                icon: Icons.local_shipping,
                title: 'Delivered reliably',
                desc:
                    'Meals arrive ready for your week—simple and predictable.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class HowItWorksSection extends StatelessWidget {
  const HowItWorksSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('How It Works'),
          SizedBox(height: 14),
          _Title(normal: 'Simple. Structured. ', highlight: 'Personalized.'),
          SizedBox(height: 18),
          Text(
            'A clear process—from intake to delivery—built around your lifestyle.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.assignment,
                title: '1) Tell us your goals',
                desc: 'Your body, your schedule, your preferences.',
              ),
              _Card(
                icon: Icons.calculate,
                title: '2) We build your plan',
                desc: 'Targets + menu choices tailored to you.',
              ),
              _Card(
                icon: Icons.done_all,
                title: '3) You just eat',
                desc: 'Fresh meals—delivered and easy to follow.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class WhyPersonalizedSection extends StatelessWidget {
  const WhyPersonalizedSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Why Personalized'),
          SizedBox(height: 14),
          _Title(normal: 'Built for ', highlight: 'your body', suffix: '.'),
          SizedBox(height: 18),
          Text(
            'Because the best plan is the one you can actually stick to.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.fitness_center,
                title: 'Goal-driven macros',
                desc: 'Weight loss, fat loss, maintenance, or performance.',
              ),
              _Card(
                icon: Icons.tune,
                title: 'Preferences respected',
                desc: 'Cuisines, dislikes, and routine-friendly meal timing.',
              ),
              _Card(
                icon: Icons.health_and_safety,
                title: 'Sustainable results',
                desc: 'Consistency beats extremes—every time.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class MenuHighlightsSection extends StatelessWidget {
  const MenuHighlightsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Menu Highlights'),
          SizedBox(height: 14),
          _Title(normal: 'Fresh, varied & ', highlight: 'delicious'),
          SizedBox(height: 18),
          Text(
            'Our menu rotates regularly to ensure freshness and variety.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.set_meal,
                title: 'High-protein staples',
                desc: 'Lean proteins + balanced carbs and fats.',
              ),
              _Card(
                icon: Icons.spa,
                title: 'Vegetable-forward options',
                desc: 'Fiber-rich meals that keep you full longer.',
              ),
              _Card(
                icon: Icons.ramen_dining,
                title: 'Global flavors',
                desc: 'Comforting, satisfying, and repeatable.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PricingSection extends StatelessWidget {
  const PricingSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Packages & Pricing'),
          SizedBox(height: 14),
          _Title(
            normal: 'Flexible plans designed ',
            highlight: 'around your\nneeds',
          ),
          SizedBox(height: 18),
          Text(
            'Choose the structure that fits your week.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.calendar_today,
                title: 'Starter',
                desc: 'A light plan to build consistency.',
              ),
              _Card(
                icon: Icons.star,
                title: 'Most Popular',
                desc: 'Best balance of coverage + flexibility.',
              ),
              _Card(
                icon: Icons.local_fire_department,
                title: 'Transformation',
                desc: 'Structured coverage for aggressive goals.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ResultsSection extends StatelessWidget {
  const ResultsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Real Results'),
          SizedBox(height: 14),
          _Title(
            normal: 'Trusted by hundreds for ',
            highlight: 'sustainable\nresults',
          ),
          SizedBox(height: 18),
          Text(
            'Consistency + structure = progress you can maintain.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 22),
        ],
      ),
    );
  }
}

class WhoIsThisForSection extends StatelessWidget {
  const WhoIsThisForSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _SectionWrap(
      child: Column(
        children: [
          _Kicker('Is This Right For You?'),
          SizedBox(height: 14),
          _Title(normal: 'Who is this ', highlight: 'program', suffix: ' for?'),
          SizedBox(height: 18),
          Text(
            'If you want structure without obsession, this is built for you.',
            textAlign: TextAlign.center,
            style: TextStyle(color: LandingTheme.muted, fontSize: 18),
          ),
          SizedBox(height: 28),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              _Card(
                icon: Icons.timer,
                title: 'Busy professionals',
                desc: 'Save time without sacrificing nutrition.',
              ),
              _Card(
                icon: Icons.trending_down,
                title: 'Weight / fat loss',
                desc: 'A plan you can sustain and repeat.',
              ),
              _Card(
                icon: Icons.fitness_center,
                title: 'Training support',
                desc: 'Fuel workouts and recover properly.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class FooterCTA extends StatelessWidget {
  final VoidCallback? onPrimaryPressed;
  const FooterCTA({super.key, this.onPrimaryPressed});

  @override
  Widget build(BuildContext context) {
    return _SectionWrap(
      child: Column(
        children: [
          const Text(
            'Start your journey today',
            style: TextStyle(color: LandingTheme.muted),
          ),
          const SizedBox(height: 14),
          const Text(
            'Start Your Personalized\nNutrition Journey',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 44,
              fontWeight: FontWeight.w900,
              color: LandingTheme.text,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'No guesswork.\nNo generic plans.\nJust food designed for you.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: LandingTheme.muted,
              fontSize: 18,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            children: [
              SizedBox(
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: onPrimaryPressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LandingTheme.surface,
                    foregroundColor: LandingTheme.brand,
                    elevation: 0,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    side: BorderSide(
                      color: LandingTheme.outline.withOpacity(0.6),
                    ),
                  ),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text(
                    'Book Assessment',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              TextButton(onPressed: () {}, child: const Text('Talk to Us')),
            ],
          ),
        ],
      ),
    );
  }
}

class Footer extends StatelessWidget {
  const Footer({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: LandingTheme.outline.withOpacity(0.6)),
        ),
        color: LandingTheme.bg,
      ),
      child: const Center(
        child: Text(
          '© 2026 NutriCore. All rights reserved. Made with ❤ for healthier living',
          style: TextStyle(color: LandingTheme.muted),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
