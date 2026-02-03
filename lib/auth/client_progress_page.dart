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

  // DB entry_type values you already use
  static const String _typeCheckin = 'checkin';
  static const String _typeCheat = 'cheat_meal';
  static const String _typeSkipped = 'skipped_meal';
  static const String _typeNote = 'note';

  // We'll store Off Days as a "note" with a predictable prefix (no SQL changes needed)
  static const String _offDaysPrefix = 'OFF_DAYS:';
  // We'll store Workouts as a "note" with a predictable prefix (no SQL changes needed)
  static const String _workoutPrefix = 'WORKOUT:';

  String _fmt(DateTime dt) {
    final d = dt.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _fmtDate(DateTime d) {
    final x = d.toLocal();
    return '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
  }

  double? _num(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t.replaceAll(',', '.'));
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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

  Future<void> _insertEntry(Map<String, dynamic> payload) async {
    try {
      await _sb.from('client_progress_entries').insert(payload);
      await _load();
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  // ------------------------------------------------------------
  // Dialogs (3 quick actions)
  // ------------------------------------------------------------

  Future<void> _openCheckinDialog() async {
    DateTime entryAt = DateTime.now();

    final wCtrl = TextEditingController();
    final bfCtrl = TextEditingController();
    final mmCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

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
          title: const Text('Add check-in'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                children: [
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
                  TextField(
                    controller: wCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg) — optional',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bfCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Body fat % — optional',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: mmCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Muscle mass (kg) — optional',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes — optional',
                    ),
                    maxLines: 2,
                  ),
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

    final payload = <String, dynamic>{
      'client_id': widget.clientId,
      'entry_at': entryAt.toIso8601String(),
      'entry_type': _typeCheckin,
      'weight_kg': _num(wCtrl.text),
      'body_fat_percent': _num(bfCtrl.text),
      'muscle_mass_kg': _num(mmCtrl.text),
      'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
    };

    wCtrl.dispose();
    bfCtrl.dispose();
    mmCtrl.dispose();
    notesCtrl.dispose();

    if (ok != true) return;
    await _insertEntry(payload);
  }

  Future<void> _openCheatOrSkippedDialog() async {
    String mode = _typeCheat; // cheat_meal or skipped_meal
    DateTime entryAt = DateTime.now();

    final cheatCtrl = TextEditingController();
    final skippedCtrl = TextEditingController();
    String? skippedSlot;
    final notesCtrl = TextEditingController();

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
          title: const Text('Log cheat / skipped meal'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    children: [
                      ChoiceChip(
                        label: const Text('Cheat meal'),
                        selected: mode == _typeCheat,
                        onSelected: (_) => setDlg(() => mode = _typeCheat),
                      ),
                      ChoiceChip(
                        label: const Text('Skipped meal'),
                        selected: mode == _typeSkipped,
                        onSelected: (_) => setDlg(() => mode = _typeSkipped),
                      ),
                    ],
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
                  if (mode == _typeCheat) ...[
                    TextField(
                      controller: cheatCtrl,
                      decoration: const InputDecoration(
                        labelText: 'What did you eat? (details)',
                      ),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes — optional',
                      ),
                      maxLines: 2,
                    ),
                  ],
                  if (mode == _typeSkipped) ...[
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: skippedCtrl,
                      decoration: const InputDecoration(
                        labelText: 'What was skipped / reason (optional)',
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes — optional',
                      ),
                      maxLines: 2,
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

    final payload = <String, dynamic>{
      'client_id': widget.clientId,
      'entry_at': entryAt.toIso8601String(),
      'entry_type': mode,
      'cheat_meal': mode == _typeCheat && cheatCtrl.text.trim().isNotEmpty
          ? cheatCtrl.text.trim()
          : null,
      'skipped_meal': mode == _typeSkipped && skippedCtrl.text.trim().isNotEmpty
          ? skippedCtrl.text.trim()
          : null,
      'skipped_meal_slot': mode == _typeSkipped ? skippedSlot : null,
      'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
    };

    cheatCtrl.dispose();
    skippedCtrl.dispose();
    notesCtrl.dispose();

    if (ok != true) return;
    await _insertEntry(payload);
  }

  Future<void> _openOffDaysDialog() async {
    DateTime from = DateTime.now();
    DateTime to = DateTime.now();
    final reasonCtrl = TextEditingController();

    Future<void> pickFrom(StateSetter setDlg) async {
      final picked = await showDatePicker(
        context: context,
        initialDate: from,
        firstDate: DateTime(2020),
        lastDate: DateTime(2035),
      );
      if (picked == null) return;
      setDlg(() {
        from = picked;
        if (to.isBefore(from)) to = from;
      });
    }

    Future<void> pickTo(StateSetter setDlg) async {
      final picked = await showDatePicker(
        context: context,
        initialDate: to.isBefore(from) ? from : to,
        firstDate: from,
        lastDate: DateTime(2035),
      );
      if (picked == null) return;
      setDlg(() => to = picked);
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add off days'),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('From: ${_fmtDate(from)}')),
                    TextButton.icon(
                      onPressed: () => pickFrom(setDlg),
                      icon: const Icon(Icons.date_range),
                      label: const Text('Pick'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: Text('To: ${_fmtDate(to)}')),
                    TextButton.icon(
                      onPressed: () => pickTo(setDlg),
                      icon: const Icon(Icons.date_range),
                      label: const Text('Pick'),
                    ),
                  ],
                ),
                const Divider(height: 24),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason / notes (optional)',
                  ),
                  maxLines: 2,
                ),
              ],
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

    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (ok != true) return;

    // Store as a normal "note" entry (no SQL changes needed)
    final range = '${_fmtDate(from)} → ${_fmtDate(to)}';
    final noteText = reason.isEmpty
        ? '$_offDaysPrefix $range'
        : '$_offDaysPrefix $range\nReason: $reason';

    // Put entry_at at noon of the "from" day (sorts nicely by start date)
    final entryAt = DateTime(from.year, from.month, from.day, 12, 0);

    await _insertEntry({
      'client_id': widget.clientId,
      'entry_at': entryAt.toIso8601String(),
      'entry_type': _typeNote,
      'notes': noteText,
    });
  }

  Future<void> _openWorkoutDialog() async {
    DateTime entryAt = DateTime.now();

    String workoutType = 'Resistance';
    final durationCtrl = TextEditingController(); // minutes
    final stepsCtrl = TextEditingController(); // steps
    final notesCtrl = TextEditingController();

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
          title: const Text('Log workout'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                children: [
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

                  DropdownButtonFormField<String>(
                    value: workoutType,
                    decoration: const InputDecoration(
                      labelText: 'Workout type',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'Resistance',
                        child: Text('Resistance training'),
                      ),
                      DropdownMenuItem(value: 'Cardio', child: Text('Cardio')),
                      DropdownMenuItem(value: 'HIIT', child: Text('HIIT')),
                      DropdownMenuItem(
                        value: 'Yoga',
                        child: Text('Yoga / Mobility'),
                      ),
                      DropdownMenuItem(value: 'Walk', child: Text('Walk')),
                      DropdownMenuItem(value: 'Other', child: Text('Other')),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDlg(() => workoutType = v);
                    },
                  ),

                  const SizedBox(height: 10),
                  TextField(
                    controller: durationCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Duration (minutes) — optional',
                    ),
                  ),

                  const SizedBox(height: 10),
                  TextField(
                    controller: stepsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Steps — optional',
                    ),
                  ),

                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes — optional',
                    ),
                    maxLines: 2,
                  ),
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

    final durationMin = int.tryParse(durationCtrl.text.trim());
    final steps = int.tryParse(stepsCtrl.text.trim());
    final notes = notesCtrl.text.trim();

    durationCtrl.dispose();
    stepsCtrl.dispose();
    notesCtrl.dispose();

    if (ok != true) return;

    final parts = <String>[workoutType];
    if (durationMin != null) parts.add('$durationMin min');
    if (steps != null) parts.add('$steps steps');

    final noteText = notes.isEmpty
        ? '$_workoutPrefix ${parts.join(' • ')}'
        : '$_workoutPrefix ${parts.join(' • ')}\nNotes: $notes';

    // Store as NOTE so we don't need DB schema changes
    await _insertEntry({
      'client_id': widget.clientId,
      'entry_at': entryAt.toIso8601String(),
      'entry_type': _typeNote,
      'notes': noteText,
    });
  }

  Future<void> _openAddMenuSheet() async {
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.monitor_weight_outlined),
              title: const Text('Add check-in'),
              subtitle: const Text('Weight, body fat, muscle mass'),
              onTap: () {
                Navigator.pop(ctx);
                _openCheckinDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.fastfood_outlined),
              title: const Text('Cheat / skipped meal'),
              subtitle: const Text('Log deviations from the plan'),
              onTap: () {
                Navigator.pop(ctx);
                _openCheatOrSkippedDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.fitness_center_outlined),
              title: const Text('Workout'),
              subtitle: const Text('Type, duration, steps'),
              onTap: () {
                Navigator.pop(ctx);
                _openWorkoutDialog();
              },
            ),

            ListTile(
              leading: const Icon(Icons.event_busy_outlined),
              title: const Text('Off days'),
              subtitle: const Text('Select a date range'),
              onTap: () {
                Navigator.pop(ctx);
                _openOffDaysDialog();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // UI
  // ------------------------------------------------------------

  Widget _hero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.deepPurple.withOpacity(0.14)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.deepPurple.withOpacity(0.08), Colors.white],
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.deepPurple.withOpacity(0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.trending_up, color: Colors.deepPurple.shade700),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Log check-ins, cheat meals, skipped meals, and off days.\n'
              'Your coach can review this to adjust your plan.',
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  Color _accentForType(String type, {required bool offDays}) {
    if (offDays) return Colors.deepPurple;
    if (type == _typeCheckin) return Colors.green;
    if (type == _typeCheat) return Colors.orange;
    if (type == _typeSkipped) return Colors.blue;
    return Colors.grey;
  }

  IconData _iconForType(String type, {required bool offDays}) {
    if (offDays) return Icons.event_busy_outlined;
    if (type == _typeCheckin) return Icons.monitor_weight_outlined;
    if (type == _typeCheat) return Icons.fastfood_outlined;
    if (type == _typeSkipped) return Icons.no_meals_outlined;
    return Icons.note_outlined;
  }

  Widget _entryCard(Map<String, dynamic> r) {
    final type = (r['entry_type'] ?? '').toString();
    final when = DateTime.tryParse(
      (r['entry_at'] ?? '').toString(),
    ); // timestamp
    final notes = (r['notes'] ?? '').toString().trim();

    final isOffDays = type == _typeNote && notes.startsWith(_offDaysPrefix);
    final isWorkout = type == _typeNote && notes.startsWith(_workoutPrefix);

    String title;
    String subtitle = '';

    if (type == _typeCheckin) {
      title = 'Check-in';
      subtitle =
          'Weight: ${r['weight_kg'] ?? '-'} kg • '
          'Body fat: ${r['body_fat_percent'] ?? '-'}% • '
          'Muscle: ${r['muscle_mass_kg'] ?? '-'} kg';
      if (notes.isNotEmpty) subtitle += '\nNotes: $notes';
    } else if (type == _typeCheat) {
      title = 'Cheat meal';
      subtitle = (r['cheat_meal'] ?? '').toString().trim();
      if (notes.isNotEmpty) subtitle += (subtitle.isEmpty ? '' : '\n') + notes;
    } else if (type == _typeSkipped) {
      title = 'Skipped meal';
      final slot = (r['skipped_meal_slot'] ?? '').toString().trim();
      final txt = (r['skipped_meal'] ?? '').toString().trim();
      subtitle = '${slot.isEmpty ? '' : 'Slot: $slot • '}$txt';
      if (notes.isNotEmpty) subtitle += (subtitle.isEmpty ? '' : '\n') + notes;
    } else if (isOffDays) {
      title = 'Off days';
      subtitle = notes.substring(_offDaysPrefix.length).trim();
    } else if (isWorkout) {
      title = 'Workout';
      subtitle = notes.substring(_workoutPrefix.length).trim();
    } else {
      title = 'Note';
      subtitle = notes;
    }
    final accent = isWorkout
        ? Colors.teal
        : _accentForType(type, offDays: isOffDays);
    final icon = isWorkout
        ? Icons.fitness_center_outlined
        : _iconForType(type, offDays: isOffDays);
    return Card(
      child: ListTile(
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: accent.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: accent),
        ),
        title: Text('${title}${when == null ? '' : ' • ${_fmt(when)}'}'),
        subtitle: subtitle.trim().isEmpty ? null : Text(subtitle),
      ),
    );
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
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddMenuSheet,
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth;
                final cols = maxW >= 1050 ? 3 : (maxW >= 700 ? 2 : 1);
                const spacing = 16.0;
                final cardW = cols == 1
                    ? maxW
                    : ((maxW - (spacing * (cols - 1))) / cols);

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                  children: [
                    _hero(),
                    const SizedBox(height: 18),

                    const Text(
                      'QUICK ADD',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.black54,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 12),

                    Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        SizedBox(
                          width: cardW,
                          child: _QuickActionCard(
                            icon: Icons.monitor_weight_outlined,
                            title: 'Body stats',
                            subtitle: 'Weight, body fat, muscle mass',
                            accent: Colors.green,
                            onTap: _openCheckinDialog,
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: _QuickActionCard(
                            icon: Icons.fastfood_outlined,
                            title: 'Cheat / Skipped',
                            subtitle: 'Log deviations from the plan',
                            accent: Colors.orange,
                            onTap: _openCheatOrSkippedDialog,
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: _QuickActionCard(
                            icon: Icons.fitness_center_outlined,
                            title: 'Workout',
                            subtitle: 'Type, duration, steps',
                            accent: Colors.teal,
                            onTap: _openWorkoutDialog,
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: _QuickActionCard(
                            icon: Icons.event_busy_outlined,
                            title: 'Off days',
                            subtitle: 'Select a date range',
                            accent: Colors.deepPurple,
                            onTap: _openOffDaysDialog,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    const Text(
                      'HISTORY',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.black54,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (_rows.isEmpty)
                      Center(
                        child: Column(
                          children: [
                            const SizedBox(height: 24),
                            const Text(
                              'No progress entries yet.',
                              style: TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: _openCheckinDialog,
                              icon: const Icon(Icons.add),
                              label: const Text('Add your first check-in'),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._rows.map(_entryCard),
                  ],
                );
              },
            ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        height: 132,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withOpacity(0.35), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 14,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Colors.black54,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Text(
                        'Add',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.arrow_forward, size: 16, color: accent),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
