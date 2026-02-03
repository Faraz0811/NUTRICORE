import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../add_dish_selection.dart';
import '../add_ingredient.dart';

import 'client_personal_info_page.dart';
import 'client_health_reports_page.dart';
import 'client_diet_chart_page.dart';
import 'client_progress_page.dart';

// Optional (not used anymore)
// import 'my_intake_form_page.dart';
class ClientHomePage extends StatelessWidget {
  final String clientId;
  final String? clientName;
  final bool adminPreview;

  const ClientHomePage({
    Key? key,
    required this.clientId,
    this.clientName,
    this.adminPreview = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final sb = Supabase.instance.client;

    final displayName = (clientName ?? '').trim();
    final heroName = displayName.isNotEmpty ? displayName : 'there';
    final initial = heroName.isNotEmpty ? heroName[0].toUpperCase() : 'C';

    // Action cards config (mirrors your Lovable menuItems)
    final actions = <_DashboardAction>[
      _DashboardAction(
        title: 'My Dishes',
        subtitle: 'Rate and review dishes',
        icon: Icons.restaurant_menu,
        accent: Colors.redAccent,
        gradientTo: Colors.orangeAccent,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AddDishSelectionPage(
                clientLock: true,
                lockedClientId: clientId,
              ),
            ),
          );
        },
      ),
      _DashboardAction(
        title: 'My Ingredients',
        subtitle: 'Set ingredient preferences & allergies',
        icon: Icons.spa,
        accent: Colors.green,
        gradientTo: Colors.teal,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  AddIngredientPage(clientLock: true, lockedClientId: clientId),
            ),
          );
        },
      ),
      _DashboardAction(
        title: 'My Personal Info',
        subtitle: 'Update phone & address',
        icon: Icons.person_outline,
        accent: Colors.blueGrey,
        gradientTo: Colors.lightBlueAccent,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClientPersonalInfoPage(
                clientId: clientId,
                clientName: clientName,
              ),
            ),
          );
        },
      ),

      _DashboardAction(
        title: 'My Health Reports',
        subtitle: 'Conditions & blood work',
        icon: Icons.monitor_heart_outlined,
        accent: Colors.purple,
        gradientTo: Colors.deepPurpleAccent,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClientHealthReportsPage(
                clientId: clientId,
                clientName: clientName,
              ),
            ),
          );
        },
      ),
      _DashboardAction(
        title: 'My Diet Chart',
        subtitle: 'View your meals (past & upcoming)',
        icon: Icons.calendar_month_outlined,
        accent: Colors.deepPurple,
        gradientTo: Colors.pinkAccent,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClientDietChartPage(
                clientId: clientId,
                clientName: clientName,
              ),
            ),
          );
        },
      ),
      _DashboardAction(
        title: 'My Progress',
        subtitle: 'Weight, cheat meals, skipped meals',
        icon: Icons.trending_up,
        accent: Colors.orange,
        gradientTo: Colors.amber,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClientProgressPage(
                clientId: clientId,
                clientName: clientName,
              ),
            ),
          );
        },
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FB),

      // Header like the Lovable UI (brand left, avatar right)
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: adminPreview
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        title: const _NutriCoreLogo(),
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.white.withOpacity(0.85),
        surfaceTintColor: Colors.transparent,
        actions: [
          _AvatarMenu(
            initial: initial,
            adminPreview: adminPreview,
            onLogout: () async {
              await sb.auth.signOut();
            },
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Colors.black12),
        ),
      ),

      // Background + centered max-width content (like max-w-5xl)
      body: Stack(
        children: [
          const _DashboardBackground(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1024),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final cols = w >= 1024 ? 3 : (w >= 700 ? 2 : 1);

                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (adminPreview) const _AdminPreviewBanner(),
                          _WelcomeHero(name: heroName),
                          const SizedBox(height: 22),
                          const Text(
                            'DASHBOARD ACTIONS',

                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.black54,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // ✅ Grid fixes the overflow + matches Lovable layout
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: actions.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: 16,
                                  mainAxisSpacing: 16,

                                  // ✅ consistent card height (prevents overflow)
                                  mainAxisExtent: 170,
                                ),
                            itemBuilder: (context, index) {
                              final a = actions[index];
                              return _ActionCard(
                                icon: a.icon,
                                title: a.title,
                                subtitle: a.subtitle,
                                accent: a.accent,
                                gradientTo: a.gradientTo,
                                onTap: a.onTap,
                              );
                            },
                          ),

                          const SizedBox(height: 22),
                          const _MotivationFooter(),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardAction {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Color gradientTo;
  final VoidCallback onTap;

  _DashboardAction({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.gradientTo,
    required this.onTap,
  });
}

class _NutriCoreLogo extends StatelessWidget {
  const _NutriCoreLogo();

  @override
  Widget build(BuildContext context) {
    final brandRed = const Color(0xFFD32F2F);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.green.shade600,
                Colors.green.shade800.withOpacity(0.85),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 10,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Text(
            'N',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic,
              fontSize: 18,
            ),
          ),
        ),
        const SizedBox(width: 10),
        RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 18, color: Colors.black87),
            children: [
              TextSpan(
                text: 'Nutri',
                style: TextStyle(
                  color: Colors.green.shade700,
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextSpan(
                text: 'Core',
                style: TextStyle(
                  color: brandRed,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AvatarMenu extends StatelessWidget {
  final String initial;
  final bool adminPreview;
  final Future<void> Function() onLogout;

  const _AvatarMenu({
    required this.initial,
    required this.adminPreview,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final avatar = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.green.withOpacity(0.20),
            Colors.green.withOpacity(0.45),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.green.shade900,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PopupMenuButton<String>(
        tooltip: 'Account',
        position: PopupMenuPosition.under,
        onSelected: (value) async {
          if (value == 'exit_preview') {
            Navigator.pop(context); // go back to admin
            return;
          }
          if (value == 'logout') {
            await onLogout();
          }
        },
        itemBuilder: (_) => [
          if (adminPreview)
            const PopupMenuItem(
              value: 'exit_preview',
              child: Text('Exit preview'),
            ),
          const PopupMenuItem(value: 'logout', child: Text('Logout')),
        ],
        child: avatar,
      ),
    );
  }
}

class _DashboardBackground extends StatelessWidget {
  const _DashboardBackground();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: true,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFFF8F7FB),
              const Color(0xFFF8F7FB),
              Colors.green.withOpacity(0.06),
            ],
          ),
        ),
        child: const Stack(
          children: [
            Positioned(
              top: -120,
              right: -120,
              child: _GlowCircle(
                size: 340,
                color: Color(0x3322C55E), // green-ish
              ),
            ),
            Positioned(
              top: 260,
              left: -140,
              child: _GlowCircle(
                size: 300,
                color: Color(0x332DD4BF), // teal-ish
              ),
            ),
            Positioned(
              bottom: -160,
              right: 220,
              child: _GlowCircle(size: 300, color: Color(0x3322C55E)),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlowCircle extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowCircle({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [BoxShadow(color: color, blurRadius: 110, spreadRadius: 40)],
      ),
    );
  }
}

class _AdminPreviewBanner extends StatelessWidget {
  const _AdminPreviewBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.deepPurple.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.deepPurple.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.lock, color: Colors.deepPurple.shade700, size: 18),
          const SizedBox(width: 8),
          Text(
            'Admin preview (locked to this client)',
            style: TextStyle(
              color: Colors.deepPurple.shade700,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeHero extends StatelessWidget {
  final String name;

  const _WelcomeHero({required this.name});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.green.withOpacity(0.14)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.green.withOpacity(0.12),
            Colors.green.withOpacity(0.04),
            Colors.white,
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: 0,
            top: 0,
            child: Icon(
              Icons.eco_outlined,
              size: 110,
              color: Colors.green.withOpacity(0.10),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome,
                      size: 16,
                      color: Colors.green.shade700,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Welcome back',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.green.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                    height: 1.05,
                  ),
                  children: [
                    const TextSpan(text: 'Good to see you, '),
                    TextSpan(
                      text: '$name!',
                      style: TextStyle(color: Colors.green.shade700),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Your personalized nutrition journey continues. Explore your dashboard to track progress, rate meals, and stay on top of your health goals.',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.black54,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final Color gradientTo;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.gradientTo,
    required this.onTap,
  });

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final to = widget.gradientTo;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: widget.onTap,
        onHover: (h) => setState(() => _hovered = h),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, _hovered ? -4 : 0, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accent.withOpacity(_hovered ? 0.55 : 0.35),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(_hovered ? 0.08 : 0.05),
                blurRadius: _hovered ? 26 : 14,
                offset: Offset(0, _hovered ? 16 : 8),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Hover gradient overlay (like Lovable)
              Positioned.fill(
                child: AnimatedOpacity(
                  opacity: _hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent.withOpacity(0.16),
                          to.withOpacity(0.10),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Icon badge
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            accent.withOpacity(0.16),
                            to.withOpacity(0.10),
                          ],
                        ),
                      ),
                      child: Icon(widget.icon, color: accent, size: 22),
                    ),
                    const SizedBox(height: 12),

                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 6),

                    // ✅ This prevents the overflow stripes
                    Text(
                      widget.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black54,
                        height: 1.25,
                      ),
                    ),

                    const Spacer(),

                    // Hover "Open" hint (optional, web vibe)
                    AnimatedOpacity(
                      opacity: _hovered ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Open',
                            style: TextStyle(
                              color: accent.withOpacity(0.95),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.arrow_right_alt,
                            size: 18,
                            color: accent.withOpacity(0.95),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MotivationFooter extends StatelessWidget {
  const _MotivationFooter();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(Icons.eco, size: 16, color: Colors.green),
          SizedBox(width: 8),
          Text(
            'Every small step counts towards a healthier you',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          SizedBox(width: 8),
          Icon(Icons.eco, size: 16, color: Colors.green),
        ],
      ),
    );
  }
}
