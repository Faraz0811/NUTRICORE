import 'package:flutter/material.dart';

class HeroSection extends StatelessWidget {
  const HeroSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: Stack(
        children: [
          // Background food imagery (soft collage)
          LayoutBuilder(
            builder: (context, constraints) {
              // 🔹 Hide background images on small screens
              if (constraints.maxWidth < 600) {
                return const SizedBox();
              }

              return Positioned.fill(
                child: Stack(
                  children: [
                    Opacity(
                      opacity: 0.22,
                      child: Row(
                        children: [
                          Expanded(
                            child: Image.asset(
                              'assets/images/food_protein.jpg',
                              fit: BoxFit.cover,
                            ),
                          ),
                          Expanded(
                            child: Image.asset(
                              'assets/images/food_breakfast.jpg',
                              fit: BoxFit.cover,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Soft white overlay
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.white.withOpacity(0.85),
                            Colors.white.withOpacity(0.75),
                            Colors.white.withOpacity(0.65),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ), // Decorative color blobs
          Positioned(
            top: -40,
            right: -180,
            child: _BlurBlob(
              color: colors.primary.withOpacity(0.08),
              size: 360,
            ),
          ),
          Positioned(
            bottom: -60,
            left: -180,
            child: _BlurBlob(
              color: colors.secondary.withOpacity(0.30),
              size: 320,
            ),
          ),

          // Foreground content
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // LEFT SIDE (text + CTA)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Badge(text: 'Nutrition made simple'),
                          const SizedBox(height: 24),

                          Text(
                            'Personalized nutrition,',
                            style: theme.textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'built around you.',
                            style: theme.textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),

                          const SizedBox(height: 24),

                          Text(
                            'Simple, personalized meal plans that fit your life. '
                            'Track your progress, stay consistent, and finally see the results you deserve.',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: colors.onBackground.withOpacity(0.85),
                              height: 1.5,
                            ),
                          ),

                          const SizedBox(height: 32),

                          Row(
                            children: [
                              ElevatedButton(
                                onPressed: () {
                                  // later: scroll to login or signup
                                },
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 32,
                                    vertical: 18,
                                  ),
                                  shape: const StadiumBorder(),
                                ),
                                child: const Text('Get started free'),
                              ),
                              const SizedBox(width: 16),
                              TextButton(
                                onPressed: () {},
                                child: const Text('See how it works'),
                              ),
                            ],
                          ),

                          const SizedBox(height: 40),

                          // Social proof
                          Row(
                            children: [
                              _AvatarStack(),
                              const SizedBox(width: 16),
                              Text(
                                '2,000+ happy members',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 40),

                    // RIGHT SIDE (daily goal card)
                    const Expanded(child: Center(child: _DailyGoalCard())),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge({required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.primary.withOpacity(0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: colors.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _BlurBlob extends StatelessWidget {
  final Color color;
  final double size;

  const _BlurBlob({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 40,
      child: Stack(
        children: List.generate(4, (i) {
          return Positioned(
            left: i * 24,
            child: CircleAvatar(
              radius: 20,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.primary.withOpacity(0.2),
            ),
          );
        }),
      ),
    );
  }
}

class _DailyGoalCard extends StatelessWidget {
  const _DailyGoalCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text(
              '🎯 Daily Goal',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text('1,850 / 2,000 cal'),
            SizedBox(height: 16),
            LinearProgressIndicator(value: 0.92),
          ],
        ),
      ),
    );
  }
}
