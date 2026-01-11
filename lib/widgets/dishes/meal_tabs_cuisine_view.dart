import 'package:flutter/material.dart';
import 'dish_card.dart';

/// Meal types you want at the top
enum MealTab { breakfast, lunch, snack, dinner }

String mealTabLabel(MealTab t) {
  switch (t) {
    case MealTab.breakfast:
      return 'Breakfast';
    case MealTab.lunch:
      return 'Lunch';
    case MealTab.snack:
      return 'Evening Snack';
    case MealTab.dinner:
      return 'Dinner';
  }
}

/// This widget renders:
/// Tabs (meal types) -> vertical cuisines -> horizontal dish cards
class MealTabsCuisineView extends StatelessWidget {
  final List<Map<String, dynamic>> dishes;

  final bool isClientMode;
  final bool showAdminActions;

  final void Function(Map<String, dynamic> dish, String rating)? onRate;
  final void Function(Map<String, dynamic> dish)? onEdit;
  final void Function(Map<String, dynamic> dish)? onDelete;

  const MealTabsCuisineView({
    super.key,
    required this.dishes,
    required this.isClientMode,
    required this.showAdminActions,
    this.onRate,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: MealTab.values.length,
      child: Column(
        children: [
          // Meal tabs
          Align(
            alignment: Alignment.centerLeft,
            child: TabBar(
              isScrollable: true,
              labelPadding: const EdgeInsets.symmetric(horizontal: 16),
              tabs: [
                for (final t in MealTab.values) Tab(text: mealTabLabel(t)),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Content
          Expanded(
            child: TabBarView(
              children: [
                for (final t in MealTab.values)
                  _MealTabBody(
                    mealTab: t,
                    dishes: dishes,
                    isClientMode: isClientMode,
                    showAdminActions: showAdminActions,
                    onRate: onRate,
                    onEdit: onEdit,
                    onDelete: onDelete,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MealTabBody extends StatelessWidget {
  final MealTab mealTab;
  final List<Map<String, dynamic>> dishes;
  final bool isClientMode;
  final bool showAdminActions;

  final void Function(Map<String, dynamic> dish, String rating)? onRate;
  final void Function(Map<String, dynamic> dish)? onEdit;
  final void Function(Map<String, dynamic> dish)? onDelete;

  const _MealTabBody({
    required this.mealTab,
    required this.dishes,
    required this.isClientMode,
    required this.showAdminActions,
    this.onRate,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    // 1) Filter to meal tab
    final tabDishes = dishes.where((d) => _mealMatchesTab(d, mealTab)).toList();

    // 2) Group by cuisine
    final Map<String, List<Map<String, dynamic>>> byCuisine = {};
    for (final dish in tabDishes) {
      final c = _cuisineOf(dish);
      (byCuisine[c] ??= []).add(dish);
    }

    // Sort cuisines (optional)
    final cuisineKeys = byCuisine.keys.toList()..sort();

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: cuisineKeys.length,
      itemBuilder: (context, index) {
        final cuisine = cuisineKeys[index];
        final cuisineDishes = byCuisine[cuisine]!;
        return _CuisineSection(
          title: cuisine,
          subtitle: '${cuisineDishes.length} dishes',
          dishes: cuisineDishes,
          isClientMode: isClientMode,
          showAdminActions: showAdminActions,
          onRate: onRate,
          onEdit: onEdit,
          onDelete: onDelete,
        );
      },
    );
  }
}

class _CuisineSection extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Map<String, dynamic>> dishes;

  final bool isClientMode;
  final bool showAdminActions;

  final void Function(Map<String, dynamic> dish, String rating)? onRate;
  final void Function(Map<String, dynamic> dish)? onEdit;
  final void Function(Map<String, dynamic> dish)? onDelete;

  const _CuisineSection({
    required this.title,
    required this.subtitle,
    required this.dishes,
    required this.isClientMode,
    required this.showAdminActions,
    this.onRate,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),

          SizedBox(
            height: 360,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: dishes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (context, i) {
                final dish = dishes[i];
                return SizedBox(
                  width: 320,
                  child: DishCard(
                    dish: dish,
                    isClientMode: isClientMode,
                    showAdminActions: showAdminActions,
                    onRate: onRate,
                    onEdit: onEdit,
                    onDelete: onDelete,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// ---------- Adaptors (edit these to match your DB field names) ----------

bool _mealMatchesTab(Map<String, dynamic> dish, MealTab tab) {
  // Adjust to your schema: maybe dish['meal'], dish['meal_type'], dish['mealType']
  final raw = (dish['meal'] ?? dish['meal_type'] ?? dish['mealType'] ?? '')
      .toString()
      .toLowerCase();

  switch (tab) {
    case MealTab.breakfast:
      return raw.contains('breakfast');
    case MealTab.lunch:
      return raw.contains('lunch');
    case MealTab.snack:
      return raw.contains('snack') || raw.contains('evening');
    case MealTab.dinner:
      return raw.contains('dinner');
  }
}

String _cuisineOf(Map<String, dynamic> dish) {
  // Adjust to your schema: maybe dish['cuisine'] or dish['cuisine_name']
  final c = dish['cuisine'] ?? dish['cuisine_name'] ?? dish['cuisineName'];
  final s = (c ?? '').toString().trim();
  return s.isEmpty ? 'Uncategorized' : s;
}
