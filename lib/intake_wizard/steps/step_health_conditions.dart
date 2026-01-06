import 'package:flutter/material.dart';
import '../../models/intake_form_model.dart';

class StepHealthConditions extends StatefulWidget {
  final IntakeForm form;
  final VoidCallback onUpdate;

  const StepHealthConditions({
    Key? key,
    required this.form,
    required this.onUpdate,
  }) : super(key: key);

  @override
  State<StepHealthConditions> createState() => _StepHealthConditionsState();
}

class _StepHealthConditionsState extends State<StepHealthConditions> {
  // Digestion issues
  List<String> digestionIssues = [];

  // Medical conditions
  List<String> medicalConditions = [];

  // Allergies
  List<String> allergies = [];

  // Foods to never include
  TextEditingController neverIncludeCtrl = TextEditingController();
  List<String> neverIncludeList = [];

  // Additional notes
  TextEditingController notesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();

    final data = widget.form.digestion ?? {}; // includes medical & allergies
    digestionIssues = List<String>.from(data['digestion_issues'] ?? []);
    medicalConditions = List<String>.from(data['medical_conditions'] ?? []);
    allergies = List<String>.from(data['allergies'] ?? []);
    neverIncludeList = List<String>.from(data['never_include'] ?? []);

    notesCtrl.text = data['notes'] ?? '';
  }

  void _saveStep() {
    widget.form.digestion = {
      'digestion_issues': digestionIssues,
      'medical_conditions': medicalConditions,
      'allergies': allergies,
      'never_include': neverIncludeList,
      'notes': notesCtrl.text,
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

  Widget _buildNeverIncludeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Foods to NEVER Include",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),

        TextField(
          controller: neverIncludeCtrl,
          decoration: InputDecoration(
            hintText: "Type a food and press Add",
            border: OutlineInputBorder(),
          ),
        ),

        const SizedBox(height: 10),

        ElevatedButton(
          onPressed: () {
            if (neverIncludeCtrl.text.trim().isNotEmpty) {
              setState(() {
                neverIncludeList.add(neverIncludeCtrl.text.trim());
                neverIncludeCtrl.clear();
                _saveStep();
              });
            }
          },
          child: const Text("Add"),
        ),

        const SizedBox(height: 10),

        Wrap(
          spacing: 8,
          children: neverIncludeList.map((item) {
            return Chip(
              label: Text(item),
              onDeleted: () {
                setState(() {
                  neverIncludeList.remove(item);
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
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Health Conditions & Restrictions",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),

          // Section A — Digestion
          _buildChipSelector("Digestion Issues:", digestionIssues, [
            "Acidity",
            "Bloating",
            "Gas",
            "Constipation",
            "Diarrhea",
            "IBS",
          ]),

          // Section B — Medical Conditions
          _buildChipSelector("Medical Conditions:", medicalConditions, [
            "Diabetes",
            "High Blood Pressure",
            "Low Blood Pressure",
            "High Cholesterol",
            "Thyroid (Hypo)",
            "Thyroid (Hyper)",
            "PCOS/PCOD",
            "Insulin Resistance",
            "Anemia",
            "Kidney Issues",
            "Liver Issues",
            "Heart Condition",
          ]),

          // Section C — Allergies
          _buildChipSelector("Allergies:", allergies, [
            "Nuts",
            "Dairy",
            "Gluten/Wheat",
            "Eggs",
            "Shellfish",
            "Soy",
            "Fruits",
            "Spices",
          ]),

          // Section D — Foods Never Include
          _buildNeverIncludeSection(),

          // Section E — Notes
          const Text(
            "Additional Notes:",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),

          TextField(
            controller: notesCtrl,
            maxLines: 3,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (_) => _saveStep(),
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
