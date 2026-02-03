import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class LandingLoginScreen extends StatelessWidget {
  const LandingLoginScreen({super.key});

  static const String _brandLogo = 'assets/brand/nutricore_logo.png';
  static const String _brandMark = 'assets/brand/nutricore_mark.png';

  @override
  Widget build(BuildContext context) {
    // Debug hint (shows in console only in debug mode)
    assert(() {
      debugPrint('✅ LandingLoginScreen built (so you ARE on this screen).');
      return true;
    }());

    return Scaffold(
      backgroundColor: const Color(0xFFF9F8F4), // warm off-white
      body: SafeArea(
        child: Column(
          children: [
            const _LandingNavbar(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: const [
                    Expanded(flex: 3, child: _HeroLeft()),
                    SizedBox(width: 32),
                    Expanded(flex: 2, child: _HeroRight()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroLeft extends StatelessWidget {
  const _HeroLeft();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Badge(text: 'Nutrition made simple'),
        const SizedBox(height: 24),

        RichText(
          text: TextSpan(
            style: const TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.w700,
              color: Color(0xFF2B2B2B),
              height: 1.1,
            ),
            children: const [
              TextSpan(text: 'Personalized\nnutrition,\n'),
              TextSpan(
                text: 'built around you.',
                style: TextStyle(color: Color(0xFF4CAF79)),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        const Text(
          'Simple, personalized meal plans that fit your life. '
          'Track your progress, stay consistent, and finally see the results you deserve.',
          style: TextStyle(fontSize: 16, height: 1.6, color: Colors.black54),
        ),

        const SizedBox(height: 32),

        Row(
          children: [
            ElevatedButton(
              onPressed: () {},
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4CAF79),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 16,
                ),
              ),
              child: const Text('Get started free'),
            ),
            const SizedBox(width: 16),
            TextButton(onPressed: () {}, child: const Text('See how it works')),
          ],
        ),

        const SizedBox(height: 32),
        const Text('2,000+ happy members'),
      ],
    );
  }
}

class _HeroRight extends StatelessWidget {
  const _HeroRight();

  static const String _brandMark = 'assets/brand/nutricore_mark.png';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 280,
          height: 280,
          decoration: const BoxDecoration(
            color: Color(0xFFEAEAEA),
            shape: BoxShape.circle,
          ),
        ),

        // ✅ Brand mark (with visible fallback if missing)
        Image.asset(
          _brandMark,
          width: 160,
          height: 160,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            debugPrint('❌ Failed to load $_brandMark -> $error');
            return const Text(
              'Brand mark missing\n(check assets/brand path)',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.red),
            );
          },
        ),

        Positioned(
          bottom: 0,
          right: 0,
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Text('🎯 Daily Goal'),
                  SizedBox(height: 8),
                  Text('1,850 / 2,000 cal'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFE6F4EC),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF4CAF79),
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _LandingNavbar extends StatelessWidget {
  const _LandingNavbar();

  static const String _brandLogo = 'assets/brand/nutricore_logo.png';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
      child: Row(
        children: [
          // ✅ Brand logo (with visible fallback if missing)
          Image.asset(
            _brandLogo,
            height: 38,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              debugPrint('❌ Failed to load $_brandLogo -> $error');
              return const Text(
                'NutriCore',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Colors.red,
                ),
              );
            },
          ),

          const Spacer(),

          const Text('About'),
          const SizedBox(width: 24),
          const Text('Features'),
          const SizedBox(width: 24),
          const Text('Menu'),
          const SizedBox(width: 24),
          const Text('Pricing'),
          const SizedBox(width: 32),

          const Text('Log in'),
          const SizedBox(width: 16),
          ElevatedButton(
            onPressed: () {},
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4CAF79),
              shape: const StadiumBorder(),
            ),
            child: const Text('Get started'),
          ),
        ],
      ),
    );
  }
}
