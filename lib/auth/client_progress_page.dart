import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ClientProgressPage extends StatefulWidget {
  final String clientId;
  final String? clientName;

  const ClientProgressPage({Key? key, required this.clientId, this.clientName})
    : super(key: key);

  @override
  State<ClientProgressPage> createState() => _ClientProgressPageState();
}

class _ClientProgressPageState extends State<ClientProgressPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  String _fmt(DateTime dt) {
    final d = dt.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final res = await _sb
          .from('client_progress_entries')
          .select()
          .eq('client_id', widget.clientId)
          .order('entry_at', ascending: false);

      _rows = List<Map<String, dynamic>>.from(res as List);
    } catch (e) {
      _error = 'Failed to load progress: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _addEntry() async {
    String entryType = 'checkin';
    DateTime entryAt = DateTime.now();

    final wCtrl = TextEditingController();
    final bfCtrl = TextEditingController();
    final mmCtrl = TextEditingController();
    final cheatCtrl = TextEditingController();
    final skippedCtrl = TextEditingController();
    String? skippedSlot;
    final notesCtrl = TextEditingController();

    double? _num(String s) {
      final t = s.trim();
      if (t.isEmpty) return null;
      return double.tryParse(t.replaceAll(',', '.'));
    }

    Future<void> pickDateTime(StateSetter setDlg) async {
      final pickedDate = await showDatePicker(
        context: context,
        initialDate: entryAt,
        firstDate: DateTime(2020),
        lastDate: DateTime(2035),
      );
      if (pickedDate == null) return;

      final pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(entryAt),
      );

      final dt = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime?.hour ?? entryAt.hour,
        pickedTime?.minute ?? entryAt.minute,
      );

      setDlg(() => entryAt = dt);
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add progress entry'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    value: entryType,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: const [
                      DropdownMenuItem(
                        value: 'checkin',
                        child: Text('Check-in (weight/body fat/etc)'),
                      ),
                      DropdownMenuItem(
                        value: 'cheat_meal',
                        child: Text('Cheat meal'),
                      ),
                      DropdownMenuItem(
                        value: 'skipped_meal',
                        child: Text('Skipped meal'),
                      ),
                      DropdownMenuItem(value: 'note', child: Text('Note')),
                    ],
                    onChanged: (v) => setDlg(() => entryType = v ?? 'checkin'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: Text('Entry time: ${_fmt(entryAt)}')),
                      TextButton.icon(
                        onPressed: () => pickDateTime(setDlg),
                        icon: const Icon(Icons.date_range),
                        label: const Text('Pick'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),

                  if (entryType == 'checkin') ...[
                    TextField(
                      controller: wCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg) — optional',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: bfCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Body fat % — optional',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: mmCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Muscle mass (kg) — optional',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes — optional',
                      ),
                      maxLines: 2,
                    ),
                  ],

                  if (entryType == 'cheat_meal') ...[
                    TextField(
                      controller: cheatCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cheat meal details',
                      ),
                      maxLines: 3,
                    ),
                  ],

                  if (entryType == 'skipped_meal') ...[
                    DropdownButtonFormField<String?>(
                      value: skippedSlot,
                      decoration: const InputDecoration(
                        labelText: 'Meal slot (optional)',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: null,
                          child: Text('Not specified'),
                        ),
                        DropdownMenuItem(value: 'meal1', child: Text('Meal 1')),
                        DropdownMenuItem(value: 'meal2', child: Text('Meal 2')),
                        DropdownMenuItem(value: 'meal3', child: Text('Meal 3')),
                        DropdownMenuItem(
                          value: 'meal4',
                          child: Text('Meal 4 / Snack'),
                        ),
                        DropdownMenuItem(
                          value: 'breakfast',
                          child: Text('Breakfast'),
                        ),
                        DropdownMenuItem(value: 'lunch', child: Text('Lunch')),
                        DropdownMenuItem(
                          value: 'dinner',
                          child: Text('Dinner'),
                        ),
                      ],
                      onChanged: (v) => setDlg(() => skippedSlot = v),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: skippedCtrl,
                      decoration: const InputDecoration(
                        labelText: 'What was skipped / reason (optional)',
                      ),
                      maxLines: 2,
                    ),
                  ],

                  if (entryType == 'note') ...[
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(labelText: 'Note'),
                      maxLines: 3,
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;

    final payload = <String, dynamic>{
      'client_id': widget.clientId,
      'entry_at': entryAt.toIso8601String(),
      'entry_type': entryType,
      'weight_kg': _num(wCtrl.text),
      'body_fat_percent': _num(bfCtrl.text),
      'muscle_mass_kg': _num(mmCtrl.text),
      'cheat_meal': cheatCtrl.text.trim().isEmpty
          ? null
          : cheatCtrl.text.trim(),
      'skipped_meal': skippedCtrl.text.trim().isEmpty
          ? null
          : skippedCtrl.text.trim(),
      'skipped_meal_slot': skippedSlot,
      'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
    };

    try {
      await _sb.from('client_progress_entries').insert(payload);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        (widget.clientName == null || widget.clientName!.trim().isEmpty)
        ? 'My Progress'
        : 'My Progress • ${widget.clientName!.trim()}';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          IconButton(icon: const Icon(Icons.add), onPressed: _addEntry),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _rows.isEmpty
          ? const Center(
              child: Text('No progress entries yet. Tap + to add one.'),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = _rows[i];
                final type = (r['entry_type'] ?? '').toString();
                final when = DateTime.tryParse(
                  (r['entry_at'] ?? '').toString(),
                );

                String title;
                String subtitle = '';

                if (type == 'checkin') {
                  title = 'Check-in';
                  subtitle =
                      'Weight: ${r['weight_kg'] ?? '-'} kg • '
                      'Body fat: ${r['body_fat_percent'] ?? '-'}% • '
                      'Muscle: ${r['muscle_mass_kg'] ?? '-'} kg';
                  final n = (r['notes'] ?? '').toString().trim();
                  if (n.isNotEmpty) subtitle += '\nNotes: $n';
                } else if (type == 'cheat_meal') {
                  title = 'Cheat meal';
                  subtitle = (r['cheat_meal'] ?? '').toString();
                } else if (type == 'skipped_meal') {
                  title = 'Skipped meal';
                  final slot = (r['skipped_meal_slot'] ?? '').toString();
                  final txt = (r['skipped_meal'] ?? '').toString();
                  subtitle = '${slot.isEmpty ? '' : 'Slot: $slot • '}$txt';
                } else {
                  title = 'Note';
                  subtitle = (r['notes'] ?? '').toString();
                }

                return Card(
                  child: ListTile(
                    title: Text('$title • ${when == null ? '' : _fmt(when)}'),
                    subtitle: subtitle.trim().isEmpty ? null : Text(subtitle),
                  ),
                );
              },
            ),
    );
  }
}
