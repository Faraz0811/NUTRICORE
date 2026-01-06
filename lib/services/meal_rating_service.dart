import 'package:supabase_flutter/supabase_flutter.dart';

class MealRatingService {
  final SupabaseClient _db = Supabase.instance.client;
  final String _table = 'meal_ratings';

  // ---------------------------------------------------------
  // Create a new rating
  // ---------------------------------------------------------
  Future<bool> addMealRating({
    required String clientId,
    required String dishId,
    required DateTime mealDate,
    required String mealType,
    required String rating,
    String? reason,
    String ratedBy = 'client',
  }) async {
    try {
      await _db.from(_table).insert({
        'client_id': clientId,
        'dish_id': dishId,
        'meal_date': mealDate.toIso8601String(),
        'meal_type': mealType,
        'rating': rating,
        'reason': reason,
        'rated_by': ratedBy,
      });

      return true;
    } catch (e) {
      print('❌ Error adding meal rating: $e');
      return false;
    }
  }

  // ---------------------------------------------------------
  // Fetch all ratings for a client
  // ---------------------------------------------------------
  Future<List<Map<String, dynamic>>> getClientRatings(String clientId) async {
    try {
      final response = await _db
          .from(_table)
          .select()
          .eq('client_id', clientId)
          .order('meal_date', ascending: false);

      return response as List<Map<String, dynamic>>;
    } catch (e) {
      print('❌ Error fetching client ratings: $e');
      return [];
    }
  }

  // ---------------------------------------------------------
  // Fetch ratings for a specific date + meal type
  // ---------------------------------------------------------
  Future<Map<String, dynamic>?> getRatingForMeal({
    required String clientId,
    required int dishId,
    required DateTime mealDate,
    required String mealType,
  }) async {
    try {
      final response = await _db
          .from(_table)
          .select()
          .eq('client_id', clientId)
          .eq('dish_id', dishId)
          .eq('meal_date', mealDate.toIso8601String())
          .eq('meal_type', mealType)
          .maybeSingle();

      return response;
    } catch (e) {
      print('❌ Error fetching single meal rating: $e');
      return null;
    }
  }

  // ---------------------------------------------------------
  // Update an existing rating
  // ---------------------------------------------------------
  Future<bool> updateMealRating({
    required String ratingId,
    required String rating,
    String? reason,
    String ratedBy = 'client',
  }) async {
    try {
      await _db
          .from(_table)
          .update({'rating': rating, 'reason': reason, 'rated_by': ratedBy})
          .eq('id', ratingId);

      return true;
    } catch (e) {
      print('❌ Error updating meal rating: $e');
      return false;
    }
  }
}
