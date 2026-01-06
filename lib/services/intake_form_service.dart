import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/intake_form_model.dart';

class IntakeFormService {
  final SupabaseClient _supabase = Supabase.instance.client;
  final String table = 'client_intake_forms';

  // ------------------------------------------------
  // CREATE new intake form
  // ------------------------------------------------
  Future<String?> createIntakeForm(IntakeForm form) async {
    try {
      final response = await _supabase
          .from(table)
          .insert(form.toJson())
          .select()
          .single();

      return response['id'];
    } catch (e) {
      print('❌ Error creating intake form: $e');
      return null;
    }
  }

  // ------------------------------------------------
  // UPDATE existing intake form
  // ------------------------------------------------
  Future<bool> updateIntakeForm(String id, IntakeForm form) async {
    try {
      await _supabase.from(table).update(form.toJson()).eq('id', id);

      return true;
    } catch (e) {
      print('❌ Error updating intake form: $e');
      return false;
    }
  }

  // ------------------------------------------------
  // FETCH form by client ID
  // (Useful for auto-loading the wizard if already filled)
  // ------------------------------------------------
  Future<IntakeForm?> getFormByClientId(String clientId) async {
    try {
      final response = await _supabase
          .from(table)
          .select()
          .eq('client_id', clientId)
          .maybeSingle();

      if (response == null) return null;

      return IntakeForm.fromJson(response);
    } catch (e) {
      print('❌ Error fetching intake form: $e');
      return null;
    }
  }

  // ------------------------------------------------
  // CHECK whether a client already has a form
  // ------------------------------------------------
  Future<bool> doesFormExistForClient(String clientId) async {
    try {
      final response = await _supabase
          .from(table)
          .select('id')
          .eq('client_id', clientId)
          .maybeSingle();

      return response != null;
    } catch (e) {
      print('❌ Error checking intake form: $e');
      return false;
    }
  }

  // ------------------------------------------------
  // FETCH form by form ID
  // (Useful for Admin editing)
  // ------------------------------------------------
  Future<IntakeForm?> getFormById(String id) async {
    try {
      final response = await _supabase
          .from(table)
          .select()
          .eq('id', id)
          .maybeSingle();

      if (response == null) return null;

      return IntakeForm.fromJson(response);
    } catch (e) {
      print('❌ Error loading form by ID: $e');
      return null;
    }
  }
}
