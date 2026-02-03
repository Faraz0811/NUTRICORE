import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ClientHealthReportsPage extends StatefulWidget {
  final String clientId;
  final String? clientName;

  const ClientHealthReportsPage({
    super.key,
    required this.clientId,
    this.clientName,
  });

  @override
  State<ClientHealthReportsPage> createState() =>
      _ClientHealthReportsPageState();
}

class _ClientHealthReportsPageState extends State<ClientHealthReportsPage> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _rowId;

  final _notesCtrl = TextEditingController();

  final Set<String> _digestion = {};
  final Set<String> _medical = {};

  List<Map<String, dynamic>> _bloodReports = [];

  static const digestionOptions = <String>[
    'Acidity',
    'Bloating',
    'Gas',
    'Constipation',
    'Diarrhea',
    'IBS',
  ];

  static const medicalOptions = <String>[
    'Diabetes',
    'High Blood Pressure',
    'Low Blood Pressure',
    'High Cholesterol',
    'Thyroid (Hypo)',
    'Thyroid (Hyper)',
    'PCOS/PCOD',
    'Insulin Resistance',
    'Anemia',
    'Kidney Issues',
    'Liver Issues',
    'Heart Condition',
  ];

  static const defaultMetrics = <String>[
    'Hemoglobin',
    'Fasting Glucose',
    'HbA1c',
    'Total Cholesterol',
    'HDL',
    'LDL',
    'Triglycerides',
    'TSH',
    'Vitamin D',
    'Vitamin B12',
  ];

  @override
  void initState() {
    super.initState();
    _loadOrCreateRow();
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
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
          .select('*')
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

        final d = data['digestion_issues'];
        if (d is List) {
          _digestion
            ..clear()
            ..addAll(d.map((e) => e.toString()));
        }

        final m = data['medical_conditions'];
        if (m is List) {
          _medical
            ..clear()
            ..addAll(m.map((e) => e.toString()));
        }

        _notesCtrl.text = (data['additional_notes'] ?? '').toString();

        final br = data['blood_reports'];
        if (br is List) {
          _bloodReports = br
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        } else {
          _bloodReports = [];
        }
      }
    } catch (e) {
      _error = 'Failed to load health data: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_rowId == null) {
      setState(() => _error = 'Internal error: intake row not found.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await Supabase.instance.client
          .from('client_intake_forms')
          .update({
            'digestion_issues': _digestion.toList(),
            'medical_conditions': _medical.toList(),
            'additional_notes': _notesCtrl.text.trim().isEmpty
                ? null
                : _notesCtrl.text.trim(),
            'blood_reports': _bloodReports,
          })
          .eq('id', _rowId);

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Health reports saved.')));
    } catch (e) {
      setState(() => _error = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _promptMetricName() async {
    final ctrl = TextEditingController();
    final res = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add metric'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'e.g. CRP, Ferritin, AST, ALT...',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    return res?.trim().isEmpty == true ? null : res;
  }

  String _summary(Map<String, dynamic> report) {
    final metrics = report['metrics'];
    if (metrics is Map) {
      final entries = metrics.entries
          .take(3)
          .map((e) => '${e.key}: ${e.value}');
      final more = metrics.length > 3 ? ' …' : '';
      return entries.join(' • ') + more;
    }
    return '';
  }

  Future<void> _editBloodReport({int? index}) async {
    DateTime selectedDate = DateTime.now();

    final Map<String, TextEditingController> ctrls = {
      for (final m in defaultMetrics) m: TextEditingController(),
    };

    // Pre-fill if editing
    if (index != null) {
      final existing = _bloodReports[index];
      final dateStr = (existing['date'] ?? '').toString();
      final parsed = DateTime.tryParse(dateStr);
      if (parsed != null) selectedDate = parsed;

      final metrics = existing['metrics'];
      if (metrics is Map) {
        for (final entry in metrics.entries) {
          final k = entry.key.toString();
          final v = entry.value;
          ctrls.putIfAbsent(k, () => TextEditingController());
          ctrls[k]!.text = v?.toString() ?? '';
        }
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx2, setDlg) => AlertDialog(
            title: Text(
              index == null ? 'Add blood report' : 'Edit blood report',
            ),
            content: SizedBox(
              width: 620,
              height: 520,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Date: ${selectedDate.toIso8601String().substring(0, 10)}',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx2,
                            initialDate: selectedDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setDlg(() => selectedDate = picked);
                          }
                        },
                        icon: const Icon(Icons.calendar_month),
                        label: const Text('Pick date'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final entry in ctrls.entries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TextField(
                              controller: entry.value,
                              decoration: InputDecoration(
                                labelText: entry.key,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final name = await _promptMetricName();
                  if (name == null) return;
                  setDlg(() {
                    ctrls.putIfAbsent(name, () => TextEditingController());
                  });
                },
                child: const Text('Add metric'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx2),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  final metrics = <String, dynamic>{};

                  for (final e in ctrls.entries) {
                    final raw = e.value.text.trim();
                    if (raw.isEmpty) continue;

                    // try parse as number, else store as string
                    final parsed = double.tryParse(raw.replaceAll(',', '.'));
                    metrics[e.key] = parsed ?? raw;
                  }

                  final report = <String, dynamic>{
                    'date': selectedDate.toIso8601String().substring(0, 10),
                    'metrics': metrics,
                  };

                  setState(() {
                    if (index == null) {
                      _bloodReports.add(report);
                    } else {
                      _bloodReports[index] = report;
                    }
                    _bloodReports.sort((a, b) {
                      final da = DateTime.tryParse(
                        (a['date'] ?? '').toString(),
                      );
                      final db = DateTime.tryParse(
                        (b['date'] ?? '').toString(),
                      );
                      if (da == null || db == null) return 0;
                      return db.compareTo(da);
                    });
                  });

                  Navigator.pop(ctx2);
                },
                child: const Text('Save report'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _deleteBloodReport(int index) {
    setState(() => _bloodReports.removeAt(index));
  }

  Widget _chipGroup(String title, List<String> options, Set<String> selected) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final opt in options)
              FilterChip(
                label: Text(opt),
                selected: selected.contains(opt),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      selected.add(opt);
                    } else {
                      selected.remove(opt);
                    }
                  });
                },
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.clientName ?? 'Client';

    return Scaffold(
      appBar: AppBar(
        title: Text('Health Reports — $name'),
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
                constraints: const BoxConstraints(maxWidth: 1000),
                child: ListView(
                  children: [
                    _chipGroup(
                      'Digestion Issues',
                      digestionOptions,
                      _digestion,
                    ),
                    const SizedBox(height: 20),
                    _chipGroup('Medical Conditions', medicalOptions, _medical),
                    const SizedBox(height: 20),

                    const Text(
                      'Additional Notes',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _notesCtrl,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: 'Anything important to mention…',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Blood Reports',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _editBloodReport(index: null),
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    if (_bloodReports.isEmpty)
                      const Text(
                        'No blood reports added yet.',
                        style: TextStyle(color: Colors.black54),
                      )
                    else
                      for (int i = 0; i < _bloodReports.length; i++)
                        Card(
                          child: ListTile(
                            title: Text(
                              (_bloodReports[i]['date'] ?? '').toString(),
                            ),
                            subtitle: Text(_summary(_bloodReports[i])),
                            onTap: () => _editBloodReport(index: i),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteBloodReport(i),
                            ),
                          ),
                        ),

                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],

                    const SizedBox(height: 18),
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
    );
  }
}
