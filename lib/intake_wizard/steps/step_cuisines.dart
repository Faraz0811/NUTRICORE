import 'package:flutter/material.dart';
import '../../models/intake_form_model.dart';

class StepCuisines extends StatefulWidget {
  final IntakeForm form;
  final VoidCallback onUpdate;

  const StepCuisines({Key? key, required this.form, required this.onUpdate})
    : super(key: key);

  @override
  State<StepCuisines> createState() => _StepCuisinesState();
}

class _StepCuisinesState extends State<StepCuisines> {
  List<String> cuisineSelection = [];
  List<String> sauceSelection = [];

  String? spiceLevel;

  @override
  void initState() {
    super.initState();

    final cuisines = widget.form.cuisines ?? {};

    cuisineSelection = List<String>.from(cuisines['preferred_cuisines'] ?? []);
    sauceSelection = List<String>.from(cuisines['preferred_sauces'] ?? []);

    spiceLevel = cuisines['spice_level'];
  }

  void _saveStep() {
    widget.form.cuisines = {
      'preferred_cuisines': cuisineSelection,
      'preferred_sauces': sauceSelection,
      'spice_level': spiceLevel,
    };

    widget.onUpdate();
  }

  Widget _buildChipSelector(
    String label,
    List<String> selection,
    List<String> options,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((item) {
            final selected = selection.contains(item);

            return FilterChip(
              label: Text(item),
              selected: selected,
              onSelected: (value) {
                setState(() {
                  if (value) {
                    selection.add(item);
                  } else {
                    selection.remove(item);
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

  Widget _buildSpiceSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Spice Tolerance",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),

        DropdownButton<String>(
          value: spiceLevel,
          hint: const Text("Select spice level"),
          isExpanded: true,
          items: const [
            DropdownMenuItem(value: "low", child: Text("Low")),
            DropdownMenuItem(value: "medium", child: Text("Medium")),
            DropdownMenuItem(value: "high", child: Text("High")),
          ],
          onChanged: (value) {
            setState(() {
              spiceLevel = value;
              _saveStep();
            });
          },
        ),

        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Cuisine & Flavor Preferences",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),

          // CUISINES
          _buildChipSelector("Preferred Cuisines:", cuisineSelection, [
            "Pan-Asian",
            "Desi",
            "Continental",
            "Fast Food",
            "Italian",
            "Middle Eastern",
            "BBQ",
            "Healthy Bowls",
          ]),

          // SAUCES
          _buildChipSelector("Preferred Sauces:", sauceSelection, [
            "Garlic Mayo",
            "Hot Sauce",
            "Soy Sauce",
            "Oyster Sauce",
            "Sweet Chili",
            "BBQ Sauce",
            "Mustard",
            "Ketchup",
          ]),

          // SPICE LEVEL
          _buildSpiceSelector(),
        ],
      ),
    );
  }
}
