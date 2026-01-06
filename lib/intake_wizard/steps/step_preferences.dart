import 'package:flutter/material.dart';
import '../../models/intake_form_model.dart';

enum PreferenceRating { loved, liked, neutral, avoid, allergic }

String prefRatingLabel(PreferenceRating r) {
  switch (r) {
    case PreferenceRating.loved:
      return 'Loved';
    case PreferenceRating.liked:
      return 'Liked';
    case PreferenceRating.neutral:
      return 'Neutral';
    case PreferenceRating.avoid:
      return 'Avoid';
    case PreferenceRating.allergic:
      return 'Allergic';
  }
}

class StepPreferences extends StatefulWidget {
  final IntakeForm form;
  final VoidCallback onUpdate;

  const StepPreferences({Key? key, required this.form, required this.onUpdate})
    : super(key: key);

  @override
  State<StepPreferences> createState() => _StepPreferencesState();
}

class _StepPreferencesState extends State<StepPreferences> {
  // Preference maps
  Map<String, String> proteinPrefs = {};
  Map<String, String> dairyPrefs = {};
  Map<String, String> pulsePrefs = {};

  List<String> dislikedVegetables = [];
  List<String> dislikedFruits = [];

  @override
  void initState() {
    super.initState();

    final prefs = widget.form.preferences ?? {};

    proteinPrefs = Map<String, String>.from(prefs['proteins'] ?? {});
    dairyPrefs = Map<String, String>.from(prefs['dairy'] ?? {});
    pulsePrefs = Map<String, String>.from(prefs['pulses'] ?? {});

    dislikedVegetables = List<String>.from(prefs['disliked_vegetables'] ?? []);
    dislikedFruits = List<String>.from(prefs['disliked_fruits'] ?? []);
  }

  void _saveStep() {
    widget.form.preferences = {
      'proteins': proteinPrefs,
      'dairy': dairyPrefs,
      'pulses': pulsePrefs,
      'disliked_vegetables': dislikedVegetables,
      'disliked_fruits': dislikedFruits,
    };

    widget.onUpdate();
  }

  Widget _buildPreferenceSelector(
    String label,
    Map<String, String> map,
    String key,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        DropdownButton<String>(
          value: map[key],
          hint: const Text("Select preference"),
          isExpanded: true,
          items: const [
            DropdownMenuItem(value: "like", child: Text("Like")),
            DropdownMenuItem(value: "neutral", child: Text("Neutral")),
            DropdownMenuItem(value: "dislike", child: Text("Dislike")),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() {
                map[key] = value;
                _saveStep();
              });
            }
          },
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _buildListSelector(
    String label,
    List<String> list,
    List<String> itemsPool,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: itemsPool.map((item) {
            final selected = list.contains(item);
            return FilterChip(
              label: Text(item),
              selected: selected,
              onSelected: (value) {
                setState(() {
                  if (value) {
                    list.add(item);
                  } else {
                    list.remove(item);
                  }
                  _saveStep();
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Ensure the new rating maps exist
    widget.form.ingredientRatings ??= {};
    widget.form.ingredientCategoryRatings ??= {};
    widget.form.cuisineRatings ??= {};

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Food Preferences",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),

          // PROTEINS
          _buildPreferenceSelector(
            "Red Meat (Beef/Mutton)",
            proteinPrefs,
            "red_meat",
          ),
          _buildPreferenceSelector(
            "Chicken (Boneless)",
            proteinPrefs,
            "chicken_boneless",
          ),
          _buildPreferenceSelector(
            "Chicken (Whole)",
            proteinPrefs,
            "chicken_whole",
          ),
          _buildPreferenceSelector("Fish", proteinPrefs, "fish"),
          _buildPreferenceSelector("Shrimps", proteinPrefs, "shrimps"),

          const SizedBox(height: 20),

          // VEGETABLES
          _buildListSelector("Vegetables you DISLIKE:", dislikedVegetables, [
            "Carrot",
            "Spinach",
            "Broccoli",
            "Cabbage",
            "Peas",
            "Capsicum",
            "Okra",
            "Mushroom",
          ]),

          const SizedBox(height: 20),

          // FRUITS
          _buildListSelector("Fruits you DISLIKE:", dislikedFruits, [
            "Banana",
            "Apple",
            "Orange",
            "Pineapple",
            "Grapes",
            "Mango",
            "Peach",
          ]),

          const SizedBox(height: 20),

          // DAIRY
          _buildPreferenceSelector("Milk", dairyPrefs, "milk"),
          _buildPreferenceSelector("Yogurt", dairyPrefs, "yogurt"),
          _buildPreferenceSelector("Cheese", dairyPrefs, "cheese"),
          _buildPreferenceSelector("Cream Cheese", dairyPrefs, "cream_cheese"),

          const SizedBox(height: 20),

          // PULSES
          _buildPreferenceSelector("Lentils (Daal)", pulsePrefs, "lentils"),
          _buildPreferenceSelector("Red Beans", pulsePrefs, "red_beans"),
          _buildPreferenceSelector("White Beans", pulsePrefs, "white_beans"),
          _buildPreferenceSelector("Chickpeas", pulsePrefs, "chickpeas"),
          _buildPreferenceSelector("Green Peas", pulsePrefs, "green_peas"),

          const SizedBox(height: 20),

          // ⭐ Advanced ingredient & cuisine ratings
          ExpansionTile(
            title: const Text(
              'Advanced ingredient & cuisine ratings',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Use for “no eggs”, “no seafood”, “loves dessert”, etc.',
              style: TextStyle(fontSize: 12),
            ),
            children: [
              // ---- Ingredient examples ----
              RatingSelectorRow(
                label: 'Eggs',
                keyName: 'egg',
                targetMap: widget.form.ingredientRatings!,
                onChanged: widget.onUpdate,
              ),
              RatingSelectorRow(
                label: 'Capsicum',
                keyName: 'capsicum',
                targetMap: widget.form.ingredientRatings!,
                onChanged: widget.onUpdate,
              ),
              RatingSelectorRow(
                label: 'Seafood (category)',
                keyName: 'fish_seafood',
                targetMap: widget.form.ingredientCategoryRatings!,
                onChanged: widget.onUpdate,
              ),

              const Divider(),

              // ---- Cuisine / tag examples ----
              RatingSelectorRow(
                label: 'Desserts / sweet tooth',
                keyName: 'dessert',
                targetMap: widget.form.cuisineRatings!,
                onChanged: widget.onUpdate,
              ),
              RatingSelectorRow(
                label: 'Chinese',
                keyName: 'chinese',
                targetMap: widget.form.cuisineRatings!,
                onChanged: widget.onUpdate,
              ),
              RatingSelectorRow(
                label: 'Pan-Asian / Wok',
                keyName: 'pan_asian',
                targetMap: widget.form.cuisineRatings!,
                onChanged: widget.onUpdate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Reusable row for selecting a rating for a given key in a map
class RatingSelectorRow extends StatelessWidget {
  final String label;
  final String keyName;
  final Map<String, dynamic> targetMap; // e.g. form.ingredientRatings!
  final VoidCallback onChanged;

  const RatingSelectorRow({
    Key? key,
    required this.label,
    required this.keyName,
    required this.targetMap,
    required this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final String? current = targetMap[keyName] as String?;

    Widget chip(String text, String value, Color color) {
      final bool selected = current == value;
      return ChoiceChip(
        label: Text(
          text,
          style: TextStyle(
            color: selected ? Colors.white : color,
            fontSize: 12,
          ),
        ),
        selected: selected,
        selectedColor: color.withOpacity(0.9),
        backgroundColor: color.withOpacity(0.1),
        onSelected: (_) {
          if (current == value) {
            targetMap.remove(keyName); // toggle off
          } else {
            targetMap[keyName] = value;
          }
          onChanged();
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: -4,
              children: [
                chip('Loved', 'loved', Colors.red),
                chip('Liked', 'liked', Colors.orange),
                chip('Neutral', 'neutral', Colors.blueGrey),
                chip('Avoid', 'avoid', Colors.brown),
                chip('Allergic', 'allergic', Colors.black87),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
