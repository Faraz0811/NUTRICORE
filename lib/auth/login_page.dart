import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/landing/hero_section.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({Key? key}) : super(key: key);

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _sb = Supabase.instance.client;

  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  bool _loading = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  bool _validate() {
    final email = _emailCtrl.text.trim().toLowerCase();
    final pass = _passCtrl.text;

    if (email.isEmpty) {
      _toast('Please enter an email');
      return false;
    }
    if (!email.contains('@') || !email.contains('.')) {
      _toast('Please enter a valid email');
      return false;
    }
    if (pass.isEmpty) {
      _toast('Please enter a password');
      return false;
    }
    if (pass.length < 6) {
      _toast('Password must be at least 6 characters');
      return false;
    }
    return true;
  }

  Future<void> _signup() async {
    if (!_validate()) return;

    setState(() => _loading = true);
    try {
      await _sb.auth.signUp(
        email: _emailCtrl.text.trim().toLowerCase(),
        password: _passCtrl.text.trim(),
      );
      _toast('Signed up successfully. Now press Login.');
    } catch (e) {
      _toast('Signup failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _login() async {
    if (!_validate()) return;

    setState(() => _loading = true);
    try {
      await _sb.auth.signInWithPassword(
        email: _emailCtrl.text.trim().toLowerCase(),
        password: _passCtrl.text.trim(),
      );
      _toast('Logged in!');
    } catch (e) {
      _toast('Login failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 900;

            // 📱 MOBILE — stacked
            if (isMobile) {
              return SingleChildScrollView(
                child: Column(
                  children: [
                    const HeroSection(),
                    const SizedBox(height: 32),
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: _loginCard(),
                    ),
                    const SizedBox(height: 48),
                  ],
                ),
              );
            }

            // 🖥️ DESKTOP / WEB — side by side
            return Row(
              children: [
                Expanded(flex: 3, child: const HeroSection()),
                Expanded(
                  flex: 2,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: _loginCard(),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // 🔹 LOGIN CARD UI (same logic, clean layout)
  Widget _loginCard() {
    return Card(
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Welcome back',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),

            TextField(
              controller: _emailCtrl,
              decoration: const InputDecoration(
                labelText: 'Email',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _passCtrl,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
            ),
            const SizedBox(height: 24),

            if (_loading)
              const CircularProgressIndicator()
            else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _login,
                  child: const Text('Login'),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _signup,
                child: const Text('Create an account'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
