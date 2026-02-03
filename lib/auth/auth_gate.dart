import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'login_page.dart';
import 'invite_code_page.dart';
import 'client_home_page.dart';
import 'staff_home_page.dart';
import '../home_navigation.dart';
import '../landing/landing_page.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({Key? key}) : super(key: key);

  Future<_Landing> _decideLanding(SupabaseClient sb, String userId) async {
    try {
      // 1) Admin?
      final adminRow = await sb
          .from('app_admins')
          .select('user_id')
          .eq('user_id', userId)
          .maybeSingle();

      if (adminRow != null) {
        return _Landing.admin();
      }

      // 2) Staff?
      final staffRow = await sb
          .from('staff_users')
          .select('role, chef_id, rider_id, is_active')
          .eq('user_id', userId)
          .maybeSingle();

      if (staffRow != null) {
        final s = Map<String, dynamic>.from(staffRow);

        final isActive = (s['is_active'] as bool?) ?? true;
        if (!isActive) {
          return _Landing.disabled(
            'Your staff account is disabled. Please contact admin.',
          );
        }

        return _Landing.staff(
          role: (s['role'] ?? 'staff').toString(),
          chefId: s['chef_id']?.toString(),
          riderId: s['rider_id']?.toString(),
        );
      }

      // 3) Client?
      final clientRow = await sb
          .from('clients')
          .select('id, full_name')
          .eq('user_id', userId)
          .maybeSingle();

      if (clientRow != null) {
        final row = Map<String, dynamic>.from(clientRow);
        return _Landing.client(
          clientId: row['id'].toString(),
          clientName: row['full_name']?.toString(),
        );
      }

      // 4) Not linked -> invite
      return _Landing.invite();
    } catch (e) {
      // If something unexpected happens, fail safe to Invite screen
      return _Landing.invite(error: e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final sb = Supabase.instance.client;

    return StreamBuilder<AuthState>(
      stream: sb.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = sb.auth.currentSession;

        if (session == null) {
          return const LandingPage();
        }
        final userId = session.user.id;

        return FutureBuilder<_Landing>(
          // key prevents weird rebuild loops for same userId
          key: ValueKey(userId),
          future: _decideLanding(sb, userId),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            final landing = snap.data ?? _Landing.invite();

            // Disabled staff (clean + readable)
            if (landing.isDisabled) {
              return _DisabledAccountPage(
                message: landing.disabledMessage ?? 'Account disabled.',
              );
            }

            if (landing.isAdmin) return const HomeNavigation();

            if (landing.isStaff) {
              return StaffHomePage(
                role: landing.staffRole ?? 'staff',
                chefId: landing.chefId,
                riderId: landing.riderId,
              );
            }

            if (landing.isClient) {
              return ClientHomePage(
                clientId: landing.clientId!,
                clientName: landing.clientName,
              );
            }

            return const InviteCodePage();
          },
        );
      },
    );
  }
}

class _DisabledAccountPage extends StatelessWidget {
  final String message;
  const _DisabledAccountPage({required this.message});

  @override
  Widget build(BuildContext context) {
    final sb = Supabase.instance.client;

    return Scaffold(
      appBar: AppBar(title: const Text('Access disabled')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.block, size: 48),
                const SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () async => sb.auth.signOut(),
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Landing {
  final bool isAdmin;

  // client
  final String? clientId;
  final String? clientName;

  // staff
  final String? staffRole;
  final String? chefId;
  final String? riderId;

  // disabled / error
  final String? disabledMessage;
  final String? error;

  const _Landing._({
    required this.isAdmin,
    this.clientId,
    this.clientName,
    this.staffRole,
    this.chefId,
    this.riderId,
    this.disabledMessage,
    this.error,
  });

  factory _Landing.admin() => const _Landing._(isAdmin: true);

  factory _Landing.invite({String? error}) =>
      _Landing._(isAdmin: false, error: error);

  factory _Landing.disabled(String message) =>
      _Landing._(isAdmin: false, disabledMessage: message);

  factory _Landing.client({required String clientId, String? clientName}) =>
      _Landing._(isAdmin: false, clientId: clientId, clientName: clientName);

  factory _Landing.staff({
    required String role,
    String? chefId,
    String? riderId,
  }) => _Landing._(
    isAdmin: false,
    staffRole: role,
    chefId: chefId,
    riderId: riderId,
  );

  bool get isClient => clientId != null;
  bool get isStaff => staffRole != null;
  bool get isDisabled => disabledMessage != null;
}
