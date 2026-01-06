import 'package:flutter/material.dart';
import '../../models/intake_form_model.dart';

class StepMeals extends StatefulWidget {
  final IntakeForm form;
  final VoidCallback onUpdate;

  const StepMeals({Key? key, required this.form, required this.onUpdate})
    : super(key: key);

  @override
  State<StepMeals> createState() => _StepMealsState();
}

class _StepMealsState extends State<StepMeals> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController breakfastCtrl = TextEditingController();
  final TextEditingController breakfastQtyCtrl = TextEditingController();

  final TextEditingController lunchCtrl = TextEditingController();
  final TextEditingController lunchQtyCtrl = TextEditingController();

  final TextEditingController dinnerCtrl = TextEditingController();
  final TextEditingController dinnerQtyCtrl = TextEditingController();

  final TextEditingController eveningSnackCtrl = TextEditingController();
  final TextEditingController eveningSnackQtyCtrl = TextEditingController();

  final TextEditingController midnightSnackCtrl = TextEditingController();
  final TextEditingController midnightSnackQtyCtrl = TextEditingController();

  bool sweetCravings = false;

  @override
  void initState() {
    super.initState();

    final meals = widget.form.meals ?? {};

    breakfastCtrl.text = meals['breakfast']?['item'] ?? '';
    breakfastQtyCtrl.text = meals['breakfast']?['quantity'] ?? '';

    lunchCtrl.text = meals['lunch']?['item'] ?? '';
    lunchQtyCtrl.text = meals['lunch']?['quantity'] ?? '';

    dinnerCtrl.text = meals['dinner']?['item'] ?? '';
    dinnerQtyCtrl.text = meals['dinner']?['quantity'] ?? '';

    eveningSnackCtrl.text = meals['evening_snack']?['item'] ?? '';
    eveningSnackQtyCtrl.text = meals['evening_snack']?['quantity'] ?? '';

    midnightSnackCtrl.text = meals['midnight_snack']?['item'] ?? '';
    midnightSnackQtyCtrl.text = meals['midnight_snack']?['quantity'] ?? '';

    final cravings = widget.form.cravings ?? {};
    sweetCravings = cravings['sweet_cravings'] ?? false;
  }

  void _saveStep() {
    widget.form.meals = {
      'breakfast': {
        'item': breakfastCtrl.text,
        'quantity': breakfastQtyCtrl.text,
      },
      'lunch': {'item': lunchCtrl.text, 'quantity': lunchQtyCtrl.text},
      'dinner': {'item': dinnerCtrl.text, 'quantity': dinnerQtyCtrl.text},
      'evening_snack': {
        'item': eveningSnackCtrl.text,
        'quantity': eveningSnackQtyCtrl.text,
      },
      'midnight_snack': {
        'item': midnightSnackCtrl.text,
        'quantity': midnightSnackQtyCtrl.text,
      },
    };

    widget.form.cravings = {'sweet_cravings': sweetCravings};

    widget.onUpdate();
  }

  Widget _buildMealField(
    String label,
    TextEditingController itemCtrl,
    TextEditingController qtyCtrl,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: itemCtrl,
                decoration: InputDecoration(
                  labelText: "$label (if any)",
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _saveStep(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 1,
              child: TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Qty",
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _saveStep(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Typical Meals",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            _buildMealField("Breakfast", breakfastCtrl, breakfastQtyCtrl),
            _buildMealField("Lunch", lunchCtrl, lunchQtyCtrl),
            _buildMealField("Dinner", dinnerCtrl, dinnerQtyCtrl),
            _buildMealField(
              "Evening Snack",
              eveningSnackCtrl,
              eveningSnackQtyCtrl,
            ),
            _buildMealField(
              "Midnight Snack",
              midnightSnackCtrl,
              midnightSnackQtyCtrl,
            ),

            const SizedBox(height: 20),
            const Text(
              "Sweet Cravings",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            SwitchListTile(
              title: const Text("Do you experience sweet cravings?"),
              value: sweetCravings,
              onChanged: (value) {
                setState(() {
                  sweetCravings = value;
                  _saveStep();
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}
