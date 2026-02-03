import 'package:flutter/material.dart';
import 'landing_theme.dart';

class LandingNavbar extends StatelessWidget {
  final VoidCallback? onAbout;
  final VoidCallback? onFeatures;
  final VoidCallback? onMenu;
  final VoidCallback? onPricing;
  final VoidCallback? onLogin;
  final VoidCallback? onGetStarted;

  const LandingNavbar({
    super.key,
    this.onAbout,
    this.onFeatures,
    this.onMenu,
    this.onPricing,
    this.onLogin,
    this.onGetStarted,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final isCompact = c.maxWidth < 900;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          decoration: BoxDecoration(
            color: LandingTheme.bg,
            border: Border(
              bottom: BorderSide(color: LandingTheme.outline.withOpacity(0.6)),
            ),
          ),
          child: Row(
            children: [
              const _Logo(),

              if (!isCompact) ...[
                Expanded(
                  child: Center(
                    child: Wrap(
                      spacing: 26,
                      children: [
                        _NavLink('About', onAbout),
                        _NavLink('Features', onFeatures),
                        _NavLink('Menu', onMenu),
                        _NavLink('Pricing', onPricing),
                      ],
                    ),
                  ),
                ),
              ] else
                const Spacer(),

              TextButton(
                onPressed: onLogin,
                style: TextButton.styleFrom(foregroundColor: LandingTheme.text),
                child: const Text('Log in'),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: onGetStarted,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LandingTheme.brand,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                ),
                child: const Text('Get started'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // Replace with your real logo asset when ready.
        // This will not crash if the asset isn't there (fallback icon).
        Image.asset(
          'assets/brand/nutricore_logo.png', // use full logo for nicer look
          height: 52, // try 48–60 until perfect
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
        const SizedBox(width: 10),
        const Text(
          'NutriCore',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: LandingTheme.text,
          ),
        ),
      ],
    );
  }
}

class _NavLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _NavLink(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(
          label,
          style: const TextStyle(
            color: LandingTheme.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
