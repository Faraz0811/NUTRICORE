import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/meal_rating_service.dart';

class RateMealPage extends StatefulWidget {
  final String clientId;
  final String dishId; // UUID string
  final String dishName;
  final DateTime mealDate;
  final String mealType; // meal1, meal2, meal3, meal4, meal5

  const RateMealPage({
    super.key,
    required this.clientId,
    required this.dishId,
    required this.dishName,
    required this.mealDate,
    required this.mealType,
  });

  @override
  State<RateMealPage> createState() => _RateMealPageState();
}

class _RateMealPageState extends State<RateMealPage> {
  final MealRatingService _ratingService = MealRatingService();

  String? selectedRating;
  final TextEditingController _reasonCtrl = TextEditingController();
  bool isSaving = false;

  Widget _ratingButton(String label, String value, Color color, String emoji) {
    final isSelected = selectedRating == value;

    return GestureDetector(
      onTap: () {
        setState(() => selectedRating = value);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.2) : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : Colors.grey.shade400,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveRating() async {
    if (selectedRating == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Please select a rating")));
      return;
    }

    setState(() => isSaving = true);

    final success = await _ratingService.addMealRating(
      clientId: widget.clientId,
      dishId: widget.dishId, // already a String
      mealDate: widget.mealDate,
      mealType: widget.mealType,
      rating: selectedRating!,
      reason: _reasonCtrl.text.trim().isEmpty ? null : _reasonCtrl.text.trim(),
      ratedBy: "client",
    );

    setState(() => isSaving = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Rating saved successfully!")),
      );
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Failed to save rating.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedDate = DateFormat('MMM d, yyyy').format(widget.mealDate);

    return Scaffold(
      appBar: AppBar(title: const Text("Rate Meal"), centerTitle: true),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Dish Name
            Text(
              widget.dishName,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),

            Text(
              "Meal: ${widget.mealType.toUpperCase()}",
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
            Text(
              "Date: $formattedDate",
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),

            const SizedBox(height: 25),

            const Text(
              "How was this meal?",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 15),

            // Rating Buttons
            _ratingButton("Loved it!", "loved", Colors.red, "❤️"),
            const SizedBox(height: 10),

            _ratingButton("Liked it", "liked", Colors.orange, "🙂"),
            const SizedBox(height: 10),

            _ratingButton("Neutral", "neutral", Colors.blueGrey, "😐"),
            const SizedBox(height: 10),

            _ratingButton("Didn't like it", "disliked", Colors.blue, "❌"),
            const SizedBox(height: 10),

            _ratingButton("Never again", "never_again", Colors.black, "🚫"),
            const SizedBox(height: 25),

            // Text Field
            const Text(
              "Tell us why (optional)",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            TextField(
              controller: _reasonCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: "Type your feedback here...",
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 30),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: isSaving ? null : _saveRating,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: isSaving
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text("Save Rating", style: TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
