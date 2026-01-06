import 'package:flutter/material.dart';
import '../../models/intake_form_model.dart';
import '../../services/intake_form_service.dart';

class StepReviewSubmit extends StatefulWidget {
  final IntakeForm form;

  const StepReviewSubmit({Key? key, required this.form}) : super(key: key);

  @override
  State<StepReviewSubmit> createState() => _StepReviewSubmitState();
}

class _StepReviewSubmitState extends State<StepReviewSubmit> {
  final IntakeFormService _service = IntakeFormService();
  bool submitting = false;

  Future<void> _submitForm() async {
    if (widget.form.id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Form ID missing — cannot submit.")),
      );
      return;
    }

    setState(() => submitting = true);

    final success = await _service.updateIntakeForm(
      widget.form.id!,
      widget.form,
    );

    setState(() => submitting = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Form submitted successfully!")),
      );

      Navigator.pop(context); // Go back after submission
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Error submitting form.")));
    }
  }

  Widget _buildSection(String title, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        child,
        const Divider(height: 30),
      ],
    );
  }

  Widget _buildMapSection(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) {
      return const Text("- No data -", style: TextStyle(color: Colors.grey));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: data.entries.map((e) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text("${e.key}: ${e.value}"),
        );
      }).toList(),
    );
  }

  Widget _buildListSection(List<dynamic>? list) {
    if (list == null || list.isEmpty) {
      return const Text("- None -", style: TextStyle(color: Colors.grey));
    }

    return Wrap(
      spacing: 8,
      children: list.map((e) => Chip(label: Text("$e"))).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Review Your Information",
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),

          // Meals Section
          _buildSection("Typical Meals", _buildMapSection(form.meals)),

          // Preferences
          _buildSection("Food Preferences", _buildMapSection(form.preferences)),

          // Cuisines
          _buildSection(
            "Cuisine & Flavor Preferences",
            _buildMapSection(form.cuisines),
          ),

          // Health Conditions
          _buildSection(
            "Health Conditions & Restrictions",
            _buildMapSection(form.digestion),
          ),

          const SizedBox(height: 20),

          // Submit Button
          Center(
            child: ElevatedButton(
              onPressed: submitting ? null : _submitForm,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 16,
                ),
              ),
              child: submitting
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text("Submit Form", style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    );
  }
}
