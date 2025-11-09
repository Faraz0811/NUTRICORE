import 'package:supabase_flutter/supabase_flutter.dart';

Future<double> toGrams({
  required String unit, // 'g','ml','piece','tsp','tbsp','mg'
  required double qty,
  required String ingredientId,
  required SupabaseClient sb,
}) async {
  if (unit == 'g') return qty;
  if (unit == 'mg') return qty * 0.001;
  if (unit == 'ml') {
    final row = await sb
        .from('ingredients_uuid')
        .select('density_g_per_ml')
        .eq('id', ingredientId)
        .limit(1)
        .single();
    final dens = (row['density_g_per_ml'] as num?)?.toDouble() ?? 1.0;
    return qty * dens;
  }
  final conv = await sb
      .from('ingredient_unit_conversions')
      .select('grams_per_unit')
      .eq('ingredient_id', ingredientId)
      .eq('unit_code', unit)
      .limit(1)
      .maybeSingle();
  final gPer = (conv?['grams_per_unit'] as num?)?.toDouble() ?? 0.0;
  if (gPer <= 0) throw Exception('Missing conversion for $unit.');
  return qty * gPer;
}
