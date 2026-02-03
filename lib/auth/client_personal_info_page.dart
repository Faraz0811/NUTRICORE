import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ClientPersonalInfoPage extends StatefulWidget {
  final String clientId;
  final String? clientName;

  const ClientPersonalInfoPage({
    super.key,
    required this.clientId,
    this.clientName,
  });

  @override
  State<ClientPersonalInfoPage> createState() => _ClientPersonalInfoPageState();
}

class _ClientPersonalInfoPageState extends State<ClientPersonalInfoPage> {
  final _formKey = GlobalKey<FormState>();

  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _rowId;

  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  String? _gender;

  @override
  void initState() {
    super.initState();
    _loadOrCreateRow();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  int? _intOrNull(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  double? _doubleOrNull(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t.replaceAll(',', '.'));
  }

  Future<void> _loadOrCreateRow() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final sb = Supabase.instance.client;

    try {
      final data = await sb
          .from('client_intake_forms')
          .select('id,email,phone,age,height_cm,gender,address,city')
          .eq('client_id', widget.clientId)
          .maybeSingle();

      if (data == null) {
        final inserted = await sb
            .from('client_intake_forms')
            .insert({'client_id': widget.clientId})
            .select('id')
            .single();

        _rowId = inserted['id'].toString();
      } else {
        _rowId = data['id'].toString();

        _emailCtrl.text = (data['email'] ?? '').toString();
        _phoneCtrl.text = (data['phone'] ?? '').toString();
        _ageCtrl.text = (data['age'] ?? '').toString();
        _heightCtrl.text = (data['height_cm'] ?? '').toString();
        _gender = data['gender']?.toString();
        _addressCtrl.text = (data['address'] ?? '').toString();
        _cityCtrl.text = (data['city'] ?? '').toString();
      }
    } catch (e) {
      _error = 'Failed to load personal info: $e';
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _error = null);

    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) return;

    if (_rowId == null) {
      setState(() => _error = 'Internal error: intake row not found.');
      return;
    }

    setState(() => _saving = true);

    final payload = <String, dynamic>{
      'email': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
      'age': _intOrNull(_ageCtrl.text),
      'height_cm': _doubleOrNull(_heightCtrl.text),
      'gender': (_gender == null || _gender!.trim().isEmpty) ? null : _gender,
      'address': _addressCtrl.text.trim().isEmpty
          ? null
          : _addressCtrl.text.trim(),
      'city': _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
    };

    try {
      await Supabase.instance.client
          .from('client_intake_forms')
          .update(payload)
          .eq('id', _rowId);

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Personal info saved.')));
      Navigator.of(context).maybePop();
    } catch (e) {
      setState(() => _error = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {IconData? icon}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: icon == null ? null : Icon(icon),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.clientName ?? 'Client';

    return Scaffold(
      appBar: AppBar(
        title: Text('Personal Info — $name'),
        actions: [
          IconButton(
            tooltip: 'Save',
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Form(
                  key: _formKey,
                  child: ListView(
                    children: [
                      const Text(
                        'Update your contact and basic information.',
                        style: TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 16),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: _dec('Email', icon: Icons.email),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: _dec(
                                'Phone / WhatsApp',
                                icon: Icons.phone,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _ageCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _dec('Age', icon: Icons.cake),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _heightCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: _dec(
                                'Height (cm)',
                                icon: Icons.height,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      DropdownButtonFormField<String>(
                        value: _gender,
                        decoration: _dec('Gender', icon: Icons.wc),
                        items: const [
                          DropdownMenuItem(value: 'Male', child: Text('Male')),
                          DropdownMenuItem(
                            value: 'Female',
                            child: Text('Female'),
                          ),
                          DropdownMenuItem(
                            value: 'Other',
                            child: Text('Other'),
                          ),
                          DropdownMenuItem(
                            value: 'Prefer not to say',
                            child: Text('Prefer not to say'),
                          ),
                        ],
                        onChanged: (v) => setState(() => _gender = v),
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _cityCtrl,
                              decoration: _dec(
                                'City',
                                icon: Icons.location_city,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _addressCtrl,
                              maxLines: 2,
                              decoration: _dec(
                                'Address',
                                icon: Icons.home_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),

                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ],

                      const SizedBox(height: 20),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.save),
                          label: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
