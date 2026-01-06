import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class InviteCodePage extends StatefulWidget {
  const InviteCodePage({Key? key}) : super(key: key);

  @override
  State<InviteCodePage> createState() => _InviteCodePageState();
}

class _InviteCodePageState extends State<InviteCodePage> {
  final _sb = Supabase.instance.client;
  final _codeCtrl = TextEditingController();
  bool _loading = false;

  Future<void> _submit() async {
    setState(() => _loading = true);

    try {
      final user = _sb.auth.currentUser;
      if (user == null) {
        throw 'Not logged in';
      }

      final code = _codeCtrl.text.trim();

      final invite = await _sb
          .from('client_invites')
          .select('id, client_id, used')
          .eq('invite_code', code)
          .eq('used', false)
          .maybeSingle();

      if (invite == null) {
        throw 'Invalid or already used invite code';
      }

      // 1) Link client -> this auth user
      await _sb
          .from('clients')
          .update({'user_id': user.id})
          .eq('id', invite['client_id']);

      // 2) Mark invite as used
      await _sb
          .from('client_invites')
          .update({
            'used': true,
            'used_by': user.id,
            'used_at': DateTime.now().toIso8601String(),
          })
          .eq('id', invite['id']);

      if (!mounted) return;

      // ✅ GO TO CLIENT HOME
      Navigator.pushReplacementNamed(context, '/client-home');
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Enter Invite Code')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Text(
              'Enter the invite code you received from Nutricore',
              style: TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _codeCtrl,
              decoration: const InputDecoration(
                labelText: 'Invite Code',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            _loading
                ? const CircularProgressIndicator()
                : ElevatedButton(
                    onPressed: _submit,
                    child: const Text('Link my account'),
                  ),
          ],
        ),
      ),
    );
  }
}
