import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/intake_form_model.dart';
import '../services/intake_form_service.dart';

// Step screens
import 'steps/step_meals.dart';
import 'steps/step_preferences.dart';
import 'steps/step_cuisines.dart';
import 'steps/step_health_conditions.dart';
import 'steps/step_review_submit.dart';

// Simple progress bar widget
class CustomProgressBar extends StatelessWidget {
  final int totalSteps;
  final int currentStep;

  const CustomProgressBar({
    Key? key,
    required this.totalSteps,
    required this.currentStep,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    double progress = (currentStep + 1) / totalSteps;

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 8,
        backgroundColor: Colors.grey.shade300,
        color: Colors.deepPurple,
      ),
    );
  }
}

class ClientFormWizard extends StatefulWidget {
  final String clientId;

  /// Optional: client's name for display in the UI
  final String? clientName;

  /// If true, wizard will open directly on the final Review step.
  final bool startAtReview;

  const ClientFormWizard({
    Key? key,
    required this.clientId,
    this.clientName,
    this.startAtReview = false,
  }) : super(key: key);
  @override
  State<ClientFormWizard> createState() => _ClientFormWizardState();
}

class _ClientFormWizardState extends State<ClientFormWizard> {
  // We will initialize this in initState with the right starting page
  late final PageController _pageController;
  final IntakeFormService _service = IntakeFormService();

  IntakeForm? form;
  int currentStep = 0;
  bool loading = true;
  @override
  @override
  void initState() {
    super.initState();

    // Decide which step/page to start on
    // 0 = Meals, 1 = Preferences, 2 = Cuisines, 3 = Health, 4 = Review
    currentStep = widget.startAtReview ? 4 : 0;

    // Initialize PageController with the same initial page
    _pageController = PageController(initialPage: currentStep);

    _loadOrCreateForm();
  }

  Future<void> _loadOrCreateForm() async {
    final existing = await _service.getFormByClientId(widget.clientId);

    if (existing != null) {
      form = existing;
    } else {
      form = IntakeForm(clientId: widget.clientId);
      final newId = await _service.createIntakeForm(form!);
      form = form!.copyWith(id: newId);
    }

    setState(() => loading = false);
  }

  Future<void> _saveForm() async {
    if (form?.id != null) {
      await _service.updateIntakeForm(form!.id!, form!);
    }
  }

  void _nextStep() async {
    if (currentStep < 4) {
      setState(() => currentStep++);
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      await _saveForm();
    }
  }

  void _previousStep() {
    if (currentStep > 0) {
      setState(() => currentStep--);
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.clientName == null
              ? "Client Intake Form"
              : "Intake – ${widget.clientName}",
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          CustomProgressBar(totalSteps: 5, currentStep: currentStep),

          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                StepMeals(form: form!, onUpdate: () => setState(() {})),
                StepPreferences(form: form!, onUpdate: () => setState(() {})),
                StepCuisines(form: form!, onUpdate: () => setState(() {})),
                StepHealthConditions(
                  form: form!,
                  onUpdate: () => setState(() {}),
                ),
                StepReviewSubmit(form: form!),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (currentStep > 0)
                  ElevatedButton(
                    onPressed: _previousStep,
                    child: const Text("Previous"),
                  ),
                const Spacer(),
                ElevatedButton(
                  onPressed: _nextStep,
                  child: Text(currentStep == 4 ? "Finish" : "Next"),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
