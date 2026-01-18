import 'package:flutter/material.dart';

class AppSession extends ChangeNotifier {
  String? _actingClientId;
  String? _actingClientName;

  String? get actingClientId => _actingClientId;
  String? get actingClientName => _actingClientName;

  bool get isImpersonating => _actingClientId != null;

  void impersonateClient({required String clientId, String? clientName}) {
    _actingClientId = clientId;
    _actingClientName = clientName;
    notifyListeners();
  }

  void stopImpersonation() {
    _actingClientId = null;
    _actingClientName = null;
    notifyListeners();
  }
}
