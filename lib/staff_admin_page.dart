import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StaffAdminPage extends StatefulWidget {
  const StaffAdminPage({Key? key}) : super(key: key);

  @override
  State<StaffAdminPage> createState() => _StaffAdminPageState();
}

class _StaffAdminPageState extends State<StaffAdminPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  // merged directory + profile
  List<Map<String, dynamic>> _staff = [];

  String _fmtDate(dynamic v) {
    if (v == null) return '-';
    final s = v.toString();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _key(String staffType, String staffId) => '$staffType|$staffId';

  IconData _iconFor(String staffType) {
    switch (staffType) {
      case 'chef':
        return Icons.restaurant;
      case 'rider':
        return Icons.delivery_dining;
      default:
        return Icons.badge;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadStaff();
  }

  Future<void> _loadStaff() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 1) Directory list from view (chefs + riders)
      final dynamic dirRows = await _sb
          .from('v_staff_directory')
          .select('staff_type, staff_id, name, contact')
          .order('staff_type')
          .order('name');

      final directory = (dirRows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      // Build id lists per type
      final chefIds = <String>[];
      final riderIds = <String>[];

      for (final d in directory) {
        final t = (d['staff_type'] ?? '').toString();
        final id = (d['staff_id'] ?? '').toString();
        if (id.isEmpty) continue;
        if (t == 'chef') chefIds.add(id);
        if (t == 'rider') riderIds.add(id);
      }

      // 2) Load profiles (salary/off-days/notes) for those staff
      final Map<String, Map<String, dynamic>> profileByKey = {};

      if (chefIds.isNotEmpty) {
        final dynamic profChef = await _sb
            .from('staff_profiles_emp')
            .select(
              'staff_type, staff_id, salary_cycle, salary_amount, salary_due_day, next_salary_date, weekly_off_days, notes',
            )
            .eq('staff_type', 'chef')
            .in_('staff_id', chefIds);

        for (final p in (profChef as List)) {
          final m = Map<String, dynamic>.from(p as Map);
          final k = _key(m['staff_type'].toString(), m['staff_id'].toString());
          profileByKey[k] = m;
        }
      }

      if (riderIds.isNotEmpty) {
        final dynamic profRider = await _sb
            .from('staff_profiles_emp')
            .select(
              'staff_type, staff_id, salary_cycle, salary_amount, salary_due_day, next_salary_date, weekly_off_days, notes',
            )
            .eq('staff_type', 'rider')
            .in_('staff_id', riderIds);

        for (final p in (profRider as List)) {
          final m = Map<String, dynamic>.from(p as Map);
          final k = _key(m['staff_type'].toString(), m['staff_id'].toString());
          profileByKey[k] = m;
        }
      }

      // 3) Merge directory + profiles
      final merged = directory.map((d) {
        final staffType = (d['staff_type'] ?? '').toString();
        final staffId = (d['staff_id'] ?? '').toString();
        final k = _key(staffType, staffId);
        final prof = profileByKey[k];

        return {
          'staff_type': staffType,
          'staff_id': staffId,
          'name': d['name'],
          'contact': d['contact'],
          'salary_cycle': prof?['salary_cycle'],
          'salary_amount': prof?['salary_amount'],
          'salary_due_day': prof?['salary_due_day'],
          'next_salary_date': prof?['next_salary_date'],
          'weekly_off_days': prof?['weekly_off_days'],
          'notes': prof?['notes'],
        };
      }).toList();

      setState(() {
        _staff = merged;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  // =============================
  // Add Chef / Add Rider (Directory)
  // =============================
  Future<void> _showAddStaffMenu() async {
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text('Add staff'),
                subtitle: Text('This adds to chefs/riders tables (directory)'),
              ),
              ListTile(
                leading: const Icon(Icons.restaurant),
                title: const Text('Add Chef'),
                onTap: () async {
                  Navigator.pop(context);
                  await _addChefDialog();
                },
              ),
              ListTile(
                leading: const Icon(Icons.delivery_dining),
                title: const Text('Add Rider'),
                onTap: () async {
                  Navigator.pop(context);
                  await _addRiderDialog();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addChefDialog() async {
    final nameCtrl = TextEditingController();
    final contactCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Chef'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Chef name *'),
              autofocus: true,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: contactCtrl,
              decoration: const InputDecoration(
                labelText: 'Contact (optional)',
              ),
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final name = nameCtrl.text.trim();
    final contact = contactCtrl.text.trim();

    if (name.isEmpty) {
      _toast('Chef name is required');
      return;
    }

    try {
      await _sb.from('chefs').insert({
        'name': name,
        if (contact.isNotEmpty) 'contact': contact,
      });

      _toast('Chef added');
      await _loadStaff();
    } catch (e) {
      _toast('Failed to add chef: $e');
    }
  }

  Future<void> _addRiderDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Rider'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Rider name *'),
              autofocus: true,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: phoneCtrl,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final name = nameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();

    if (name.isEmpty) {
      _toast('Rider name is required');
      return;
    }

    try {
      await _sb.from('riders').insert({
        'name': name,
        if (phone.isNotEmpty) 'phone': phone,
      });

      _toast('Rider added');
      await _loadStaff();
    } catch (e) {
      _toast('Failed to add rider: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _staff.where((s) => s['next_salary_date'] != null).toList()
      ..sort(
        (a, b) => a['next_salary_date'].toString().compareTo(
          b['next_salary_date'].toString(),
        ),
      );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff Admin • Appraisals & Salary'),
        actions: [
          IconButton(
            tooltip: 'Add staff',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: _loading ? null : _showAddStaffMenu,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _loadStaff,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error:\n$_error'))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (upcoming.isNotEmpty) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Upcoming Salary Dates',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...upcoming.take(8).map((s) {
                            final name = (s['name'] ?? '').toString().trim();
                            final type = (s['staff_type'] ?? 'staff')
                                .toString();
                            final date = _fmtDate(s['next_salary_date']);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      name.isEmpty
                                          ? '(${type.toUpperCase()}) ${s['staff_id']}'
                                          : '$name  •  ${type.toUpperCase()}',
                                    ),
                                  ),
                                  Text(date),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(
                          'Staff List (${_staff.length})',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Tap a staff member to edit salary/off-days and add appraisals',
                        ),
                      ),
                      const Divider(height: 1),
                      ..._staff.map((s) {
                        final staffType = (s['staff_type'] ?? '').toString();
                        final staffId = (s['staff_id'] ?? '').toString();
                        final name = (s['name'] ?? '').toString().trim();
                        final contact = (s['contact'] ?? '').toString().trim();
                        final nextSalary = _fmtDate(s['next_salary_date']);

                        return ListTile(
                          leading: Icon(_iconFor(staffType)),
                          title: Text(name.isEmpty ? staffId : name),
                          subtitle: Text(
                            '${staffType.toUpperCase()}'
                            '${contact.isNotEmpty ? " • $contact" : ""}'
                            ' • Next salary: $nextSalary',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => StaffDetailPage(
                                  staffType: staffType,
                                  staffId: staffId,
                                  initialName: name,
                                  initialContact: contact,
                                ),
                              ),
                            );
                            _loadStaff();
                          },
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

// ==========================
// Staff Detail (directory staff)
// ==========================
class StaffDetailPage extends StatefulWidget {
  final String staffType; // chef | rider
  final String staffId; // uuid
  final String? initialName;
  final String? initialContact;

  const StaffDetailPage({
    Key? key,
    required this.staffType,
    required this.staffId,
    this.initialName,
    this.initialContact,
  }) : super(key: key);

  @override
  State<StaffDetailPage> createState() => _StaffDetailPageState();
}

class _StaffDetailPageState extends State<StaffDetailPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  String _name = '';
  String _contact = '';

  final _salaryAmountCtrl = TextEditingController();
  final _salaryDueDayCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _salaryCycle = 'monthly';
  DateTime? _nextSalaryDate;
  final Set<int> _offDays = {}; // 0=Sun ... 6=Sat

  List<Map<String, dynamic>> _appraisals = [];

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void initState() {
    super.initState();
    _name = (widget.initialName ?? '').trim();
    _contact = (widget.initialContact ?? '').trim();
    _loadAll();
  }

  @override
  void dispose() {
    _salaryAmountCtrl.dispose();
    _salaryDueDayCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // base info
      final base = await _sb
          .from('v_staff_directory')
          .select('name, contact')
          .eq('staff_type', widget.staffType)
          .eq('staff_id', widget.staffId)
          .maybeSingle();

      if (base != null) {
        final b = Map<String, dynamic>.from(base);
        _name = (b['name'] ?? '').toString().trim();
        _contact = (b['contact'] ?? '').toString().trim();
      }

      // profile
      final prof = await _sb
          .from('staff_profiles_emp')
          .select(
            'staff_type, staff_id, salary_cycle, salary_amount, salary_due_day, next_salary_date, weekly_off_days, notes',
          )
          .eq('staff_type', widget.staffType)
          .eq('staff_id', widget.staffId)
          .maybeSingle();

      if (prof != null) {
        final p = Map<String, dynamic>.from(prof);

        _salaryCycle = (p['salary_cycle'] ?? 'monthly').toString();

        final amt = p['salary_amount'];
        _salaryAmountCtrl.text = amt == null ? '' : amt.toString();

        final dueDay = p['salary_due_day'];
        _salaryDueDayCtrl.text = dueDay == null ? '' : dueDay.toString();

        final ns = p['next_salary_date'];
        if (ns != null) {
          final s = ns.toString().substring(0, 10);
          _nextSalaryDate = DateTime.tryParse(s);
        } else {
          _nextSalaryDate = null;
        }

        _notesCtrl.text = (p['notes'] ?? '').toString();

        _offDays.clear();
        final w = p['weekly_off_days'];
        if (w is List) {
          for (final v in w) {
            final n = int.tryParse(v.toString());
            if (n != null) _offDays.add(n);
          }
        }
      } else {
        _salaryCycle = 'monthly';
        _salaryAmountCtrl.text = '';
        _salaryDueDayCtrl.text = '';
        _nextSalaryDate = null;
        _offDays.clear();
        _notesCtrl.text = '';
      }

      // appraisals
      final dynamic rows = await _sb
          .from('staff_appraisals_emp')
          .select(
            'id, event_date, event_type, rating, amount, note, created_at',
          )
          .eq('staff_type', widget.staffType)
          .eq('staff_id', widget.staffId)
          .order('event_date', ascending: false)
          .order('created_at', ascending: false)
          .limit(200);

      _appraisals = (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pickNextSalaryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextSalaryDate ?? DateTime.now(),
      firstDate: DateTime(2023),
      lastDate: DateTime(2035),
    );
    if (picked != null) setState(() => _nextSalaryDate = picked);
  }

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    try {
      final salaryAmount = double.tryParse(_salaryAmountCtrl.text.trim());
      final dueDay = int.tryParse(_salaryDueDayCtrl.text.trim());

      final payload = <String, dynamic>{
        'staff_type': widget.staffType,
        'staff_id': widget.staffId,
        'salary_cycle': _salaryCycle,
        'salary_amount': salaryAmount,
        'salary_due_day': dueDay,
        'next_salary_date': _nextSalaryDate == null
            ? null
            : _fmt(_nextSalaryDate!),
        'weekly_off_days': _offDays.toList()..sort(),
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

      await _sb
          .from('staff_profiles_emp')
          .upsert(payload, onConflict: 'staff_type,staff_id');

      _toast('Saved');
    } catch (e) {
      _toast('Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addAppraisalDialog() async {
    DateTime date = DateTime.now();
    String type = 'note';
    int? rating;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    Future<void> pickDate() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2023),
        lastDate: DateTime(2035),
      );
      if (picked != null) date = picked;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setD) {
            return AlertDialog(
              title: const Text('Add appraisal entry'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Date: ${_fmt(date)}')),
                        TextButton(
                          onPressed: () async {
                            await pickDate();
                            setD(() {});
                          },
                          child: const Text('Pick'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: type,
                      items: const [
                        DropdownMenuItem(
                          value: 'praise',
                          child: Text('Praise / Good job'),
                        ),
                        DropdownMenuItem(
                          value: 'warning',
                          child: Text('Warning'),
                        ),
                        DropdownMenuItem(
                          value: 'fine',
                          child: Text('Fine (negative amount)'),
                        ),
                        DropdownMenuItem(
                          value: 'bonus',
                          child: Text('Bonus (positive amount)'),
                        ),
                        DropdownMenuItem(value: 'late', child: Text('Late')),
                        DropdownMenuItem(
                          value: 'absence',
                          child: Text('Absent'),
                        ),
                        DropdownMenuItem(value: 'note', child: Text('Note')),
                      ],
                      onChanged: (v) => setD(() => type = v ?? 'note'),
                      decoration: const InputDecoration(labelText: 'Type'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int?>(
                      value: rating,
                      items: const [
                        DropdownMenuItem(value: null, child: Text('No rating')),
                        DropdownMenuItem(value: 1, child: Text('⭐ 1')),
                        DropdownMenuItem(value: 2, child: Text('⭐⭐ 2')),
                        DropdownMenuItem(value: 3, child: Text('⭐⭐⭐ 3')),
                        DropdownMenuItem(value: 4, child: Text('⭐⭐⭐⭐ 4')),
                        DropdownMenuItem(value: 5, child: Text('⭐⭐⭐⭐⭐ 5')),
                      ],
                      onChanged: (v) => setD(() => rating = v),
                      decoration: const InputDecoration(labelText: 'Rating'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Amount (optional)',
                        hintText: 'e.g. 500 or -200',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Note',
                        hintText: 'What happened?',
                      ),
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
                  child: const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );

    if (ok != true) return;

    try {
      final amount = double.tryParse(amountCtrl.text.trim());

      final payload = <String, dynamic>{
        'staff_type': widget.staffType,
        'staff_id': widget.staffId,
        'event_date': _fmt(date),
        'event_type': type,
        'rating': rating,
        'amount': amount,
        'note': noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
        'created_by': _sb.auth.currentUser?.id,
      };

      await _sb.from('staff_appraisals_emp').insert(payload);
      await _loadAll();
      _toast('Appraisal added');
    } catch (e) {
      _toast('Add failed: $e');
    }
  }

  Future<void> _deleteAppraisal(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete entry?'),
        content: const Text(
          'This will remove the appraisal entry permanently.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _sb.from('staff_appraisals_emp').delete().eq('id', id);
      await _loadAll();
      _toast('Deleted');
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  String _offDayLabel(int d) {
    const names = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return names[d.clamp(0, 6)];
  }

  @override
  Widget build(BuildContext context) {
    final displayName = _name.isNotEmpty ? _name : widget.staffId;

    return Scaffold(
      appBar: AppBar(
        title: Text('Staff Detail • ${widget.staffType.toUpperCase()}'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadAll,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _addAppraisalDialog,
              icon: const Icon(Icons.add),
              label: const Text('Add appraisal'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error:\n$_error'))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_contact.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('Contact: $_contact'),
                        ],
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: _salaryCycle,
                          items: const [
                            DropdownMenuItem(
                              value: 'monthly',
                              child: Text('Monthly'),
                            ),
                            DropdownMenuItem(
                              value: 'weekly',
                              child: Text('Weekly'),
                            ),
                            DropdownMenuItem(
                              value: 'biweekly',
                              child: Text('Biweekly'),
                            ),
                            DropdownMenuItem(
                              value: 'custom',
                              child: Text('Custom'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _salaryCycle = v ?? 'monthly'),
                          decoration: const InputDecoration(
                            labelText: 'Salary cycle',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _salaryAmountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Salary amount (optional)',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _salaryDueDayCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Salary due day (1-31)',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Next salary date: ${_nextSalaryDate == null ? "-" : _fmt(_nextSalaryDate!)}',
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _pickNextSalaryDate,
                              icon: const Icon(Icons.date_range),
                              label: const Text('Pick'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text('Weekly off days'),
                        Wrap(
                          spacing: 8,
                          children: List.generate(7, (i) {
                            final on = _offDays.contains(i);
                            return FilterChip(
                              selected: on,
                              label: Text(_offDayLabel(i)),
                              onSelected: (v) => setState(() {
                                if (v) {
                                  _offDays.add(i);
                                } else {
                                  _offDays.remove(i);
                                }
                              }),
                            );
                          }),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _notesCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Notes (internal)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _saving ? null : _saveProfile,
                                icon: const Icon(Icons.save),
                                label: Text(
                                  _saving ? 'Saving...' : 'Save profile',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      const ListTile(
                        title: Text('Appraisal history'),
                        subtitle: Text(
                          'Fines/bonuses/ratings/notes (admin only)',
                        ),
                      ),
                      const Divider(height: 1),
                      if (_appraisals.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('No entries yet. Tap “Add appraisal”.'),
                        )
                      else
                        ..._appraisals.map((a) {
                          final id = a['id'].toString();
                          final date =
                              a['event_date']?.toString().substring(0, 10) ??
                              '-';
                          final type = (a['event_type'] ?? '').toString();
                          final rating = a['rating'];
                          final amount = a['amount'];
                          final note = (a['note'] ?? '').toString();

                          final metaParts = <String>[
                            date,
                            type.toUpperCase(),
                            if (rating != null) '⭐$rating',
                            if (amount != null) 'Rs ${amount.toString()}',
                          ];

                          return ListTile(
                            title: Text(metaParts.join(' • ')),
                            subtitle: note.isEmpty ? null : Text(note),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteAppraisal(id),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
