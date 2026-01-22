// ======================================================
// DELIVERY REPORT PAGE — SEARCHABLE + PDF EXPORT + 3 VIEWS
// ======================================================

import 'dart:html' as html; // Web download API
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum _ReportView { detailed, compact, mealSets }

class _DishLine {
  final String dishId;
  final int servings;
  final String preset;

  const _DishLine({
    required this.dishId,
    required this.servings,
    required this.preset,
  });
}

class _SetClientInfo {
  final String name;
  final String notes;

  const _SetClientInfo({required this.name, required this.notes});

  bool get hasNotes => notes.trim().isNotEmpty;
}

class _MealSetReportGroup {
  final String key;
  final Map<int, List<_DishLine>> meals; // template meals per client
  final List<_SetClientInfo> clients;

  _MealSetReportGroup({
    required this.key,
    required this.meals,
    required this.clients,
  });
}

class DeliveryReportPage extends StatefulWidget {
  final DateTime date;
  final List<Map<String, dynamic>> data;
  final List<Map<String, dynamic>> dishes;

  const DeliveryReportPage({
    Key? key,
    required this.date,
    required this.data,
    required this.dishes,
  }) : super(key: key);

  @override
  State<DeliveryReportPage> createState() => _DeliveryReportPageState();
}

class _DeliveryReportPageState extends State<DeliveryReportPage> {
  final _sb = Supabase.instance.client;

  // ⭐ Preset email groups
  final Map<String, String> _emailPresets = {
    'Writers': 'writer1@email.com, writer2@email.com',
    'Kitchen': 'kitchen@email.com',
    'Management': 'faraz.anwer.mdc@gmail.com',
  };

  String _search = '';
  _ReportView _view = _ReportView.detailed; // ⭐ 3 views now
  String? _selectedEmailPreset;

  // ✅ Saved recipients
  static const String _emailPrefsKey = 'delivery_report_recipients_v1';
  String _savedRecipientsRaw = '';

  @override
  void initState() {
    super.initState();
    _loadSavedRecipients();
    _selectedEmailPreset = 'Writers';
  }

  Future<void> _loadSavedRecipients() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _savedRecipientsRaw = prefs.getString(_emailPrefsKey) ?? '';
    });
  }

  Future<void> _saveRecipientsRaw(String raw) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_emailPrefsKey, raw);
    if (!mounted) return;
    setState(() => _savedRecipientsRaw = raw);
  }

  List<String> _parseRecipients(String raw) {
    // comma / newline / semicolon separated
    return raw
        .split(RegExp(r'[,\n;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String get _dateStr => DateFormat('yyyy-MM-dd').format(widget.date);

  String get _reportTitle {
    return _view == _ReportView.mealSets
        ? 'Meal Set Delivery Report – $_dateStr'
        : 'Delivery Report – $_dateStr';
  }

  String get _pdfFileName {
    return _view == _ReportView.mealSets
        ? 'meal-set-delivery-report-$_dateStr.pdf'
        : 'delivery-report-$_dateStr.pdf';
  }

  // ======================================================
  // FILTER CLIENTS
  // ======================================================
  List<Map<String, dynamic>> get _filtered {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return widget.data;

    return widget.data.where((row) {
      final c = row['client'] as Map<String, dynamic>;
      final name = (c['full_name'] ?? '').toString().toLowerCase();
      return name.contains(q);
    }).toList();
  }

  Map<String, dynamic>? _dishById(String id) {
    return widget.dishes.firstWhere(
      (d) => d['id'].toString() == id,
      orElse: () => <String, dynamic>{},
    );
  }

  // ======================================================
  // PRESET HELPERS
  // ======================================================
  bool _isNormalPreset(String preset) {
    final p = preset.trim().toLowerCase();
    return p.isEmpty || p == 'normal';
  }

  String _presetSuffix(String preset) {
    final p = preset.trim();
    if (_isNormalPreset(p)) return '';
    return ' ($p)';
  }

  // For grouping keys: treat empty + "Normal" as the same thing
  String _normalizePresetForKey(String preset) {
    final p = preset.trim();
    if (_isNormalPreset(p)) return '';
    return p;
  }

  // ======================================================
  // MEAL SET GROUPING (FROM DELIVERY REPORT DATA)
  // ======================================================
  List<_DishLine> _dishLinesFromMeal(dynamic meal) {
    final out = <_DishLine>[];
    if (meal == null) return out;

    final dishes = meal.dishes as List;
    for (final d in dishes) {
      final dishId = (d.dishId ?? '').toString();
      if (dishId.trim().isEmpty) continue;

      final servings = int.tryParse(d.servings.toString()) ?? 0;
      if (servings <= 0) continue;

      final preset = (d.preset ?? '').toString();

      out.add(_DishLine(dishId: dishId, servings: servings, preset: preset));
    }
    return out;
  }

  String _mealSetKeyFromMeals(Map? meals) {
    final parts = <String>[];

    for (final mealNum in [1, 2, 3, 4]) {
      final meal = meals?[mealNum];
      final dishLines = meal == null
          ? const <_DishLine>[]
          : _dishLinesFromMeal(meal);

      final tokens = dishLines.map((dl) {
        final presetKey = _normalizePresetForKey(dl.preset);
        return '${dl.dishId}^${dl.servings}^$presetKey';
      }).toList()..sort();

      parts.add('M$mealNum:${tokens.join(",")}');
    }

    return parts.join('|');
  }

  List<_MealSetReportGroup> get _mealSetGroups {
    final Map<String, Map<int, List<_DishLine>>> mealsByKey = {};
    final Map<String, List<_SetClientInfo>> clientsByKey = {};

    for (final row in _filtered) {
      final client = row['client'] as Map<String, dynamic>;
      final name = (client['full_name'] ?? 'Unnamed').toString();
      final notes = (row['notes'] ?? '').toString();

      final meals = row['meals'] as Map?;
      final key = _mealSetKeyFromMeals(meals);

      if (!mealsByKey.containsKey(key)) {
        final template = <int, List<_DishLine>>{};
        for (final mealNum in [1, 2, 3, 4]) {
          final meal = meals?[mealNum];
          template[mealNum] = meal == null
              ? <_DishLine>[]
              : _dishLinesFromMeal(meal);
        }
        mealsByKey[key] = template;
        clientsByKey[key] = <_SetClientInfo>[];
      }

      clientsByKey[key]!.add(_SetClientInfo(name: name, notes: notes));
    }

    final groups = mealsByKey.entries.map((e) {
      final clients = clientsByKey[e.key] ?? <_SetClientInfo>[];

      clients.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

      return _MealSetReportGroup(key: e.key, meals: e.value, clients: clients);
    }).toList();

    groups.sort((a, b) {
      final byCount = b.clients.length.compareTo(a.clients.length);
      if (byCount != 0) return byCount;
      return a.key.compareTo(b.key);
    });

    return groups;
  }

  String _mealLineText(int mealNum, List<_DishLine> dishLines) {
    if (dishLines.isEmpty) return "-";

    return dishLines
        .map((dl) {
          final dish = _dishById(dl.dishId);
          final name = (dish?['name'] ?? "Unnamed").toString();
          final preset = _presetSuffix(dl.preset);
          return "$name ×${dl.servings}$preset";
        })
        .join(", ");
  }

  // ======================================================
  // PDF BUILDING
  // ======================================================
  Future<Uint8List> _buildPdfBytes() async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) {
          final widgets = <pw.Widget>[
            pw.Text(
              _reportTitle,
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 16),
          ];

          if (_view == _ReportView.mealSets) {
            final groups = _mealSetGroups;
            for (int i = 0; i < groups.length; i++) {
              widgets.add(_buildMealSetBlockPdf(groups[i], i + 1));
              widgets.add(pw.SizedBox(height: 12));
            }
          } else {
            widgets.addAll(_filtered.map(_buildClientBlockPdf));
          }

          return widgets;
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget _buildMealSetBlockPdf(_MealSetReportGroup g, int setNo) {
    final clientsWithNotes = g.clients.where((c) => c.hasNotes).toList();

    pw.Widget mealSection(int mealNum) {
      final dishLines = g.meals[mealNum] ?? const <_DishLine>[];
      if (dishLines.isEmpty) return pw.SizedBox.shrink();

      final label = (mealNum == 4) ? "Snack / Other" : "Meal $mealNum";

      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
          ),
          ...dishLines.map((dl) {
            final dish = _dishById(dl.dishId);
            final name = (dish?['name'] ?? "Unnamed").toString();

            final preset = _isNormalPreset(dl.preset)
                ? ""
                : " (${dl.preset.trim()})";

            return pw.Padding(
              padding: const pw.EdgeInsets.only(left: 10, bottom: 2),
              child: pw.Text(
                "• $name ×${dl.servings}$preset",
                style: pw.TextStyle(fontSize: 11),
              ),
            );
          }),
          pw.SizedBox(height: 6),
        ],
      );
    }

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            "Set $setNo — ${g.clients.length} clients",
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          mealSection(1),
          mealSection(2),
          mealSection(3),
          mealSection(4),
          pw.SizedBox(height: 6),
          pw.Text(
            "Clients:",
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            g.clients.map((c) => c.name).join(", "),
            style: pw.TextStyle(fontSize: 10),
          ),
          if (clientsWithNotes.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              "Client notes:",
              style: pw.TextStyle(fontSize: 11, fontStyle: pw.FontStyle.italic),
            ),
            pw.SizedBox(height: 4),
            ...clientsWithNotes.map(
              (c) => pw.Text(
                "• ${c.name}: ${c.notes}",
                style: pw.TextStyle(fontSize: 9),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ======================================================
  // PDF EXPORT (WEB)
  // ======================================================
  Future<void> _exportPdf() async {
    final bytes = await _buildPdfBytes();

    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    html.AnchorElement(href: url)
      ..download = _pdfFileName
      ..click();

    html.Url.revokeObjectUrl(url);
  }

  // ======================================================
  // EMAIL (Supabase Edge Function)
  // ======================================================
  Future<void> _emailReport() async {
    final toCtrl = TextEditingController(text: _savedRecipientsRaw);
    final subjectCtrl = TextEditingController(text: _reportTitle);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Email delivery report'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _emailPresets.entries.map((entry) {
                  final selected = _selectedEmailPreset == entry.key;

                  return ChoiceChip(
                    label: Text(entry.key),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _selectedEmailPreset = entry.key;
                        toCtrl.text = entry.value;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: toCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Recipients (comma or new-line separated)',
                  hintText: 'rider1@email.com, rider2@email.com',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Tip: This will send the PDF as an attachment (no download needed).',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('Send'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final raw = toCtrl.text.trim();
    final to = _parseRecipients(raw);

    if (to.isEmpty) {
      _toast('Please enter at least one recipient email.');
      return;
    }

    await _saveRecipientsRaw(raw);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: SizedBox(
          height: 70,
          child: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('Sending email...')),
            ],
          ),
        ),
      ),
    );

    try {
      final pdfBytes = await _buildPdfBytes();
      final pdfBase64 = base64Encode(pdfBytes);

      final res = await _sb.functions.invoke(
        'send-delivery-report',
        body: {
          'to': to,
          'dateStr': _dateStr,
          'subject': subjectCtrl.text.trim(),
          'pdfBase64': pdfBase64,
        },
      );

      if (mounted) Navigator.pop(context);

      if (res.status != 200) {
        _toast('Email failed (status ${res.status}): ${res.data}');
        return;
      }

      _toast('Email sent ✅');
      setState(() => _selectedEmailPreset = null);
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _toast('Email failed: $e');
    }
  }

  // ======================================================
  // PDF: CLIENT BLOCK (DETAILED/COMPACT EXPORT)
  // ======================================================
  pw.Widget _buildClientBlockPdf(Map<String, dynamic> row) {
    final client = row['client'] as Map<String, dynamic>;
    final meals = row['meals'] as Map?;
    final notes = (row['notes'] ?? '').toString();

    final children = <pw.Widget>[
      pw.Text(
        (client['full_name'] ?? "Unnamed").toString(),
        style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text("Date: $_dateStr", style: pw.TextStyle(fontSize: 10)),
      if (notes.trim().isNotEmpty)
        pw.Text(
          "Client notes: $notes",
          style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic),
        ),
      pw.SizedBox(height: 8),
    ];

    if (meals != null) {
      for (final mealNum in [1, 2, 3, 4]) {
        final meal = meals[mealNum];
        if (meal == null) continue;

        final dishes = meal.dishes as List;
        if (dishes.isEmpty) continue;

        final label = (mealNum == 4) ? "Snack / Other" : "Meal $mealNum";

        children.add(
          pw.Text(
            label,
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
          ),
        );

        for (final d in dishes) {
          final dish = _dishById(d.dishId.toString());
          final name = (dish?['name'] ?? "Unnamed").toString();

          final presetRaw = d.preset.toString();
          final preset = _isNormalPreset(presetRaw)
              ? ""
              : " (${presetRaw.trim()})";

          children.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(left: 10, bottom: 2),
              child: pw.Text(
                "• $name ×${d.servings}$preset",
                style: pw.TextStyle(fontSize: 11),
              ),
            ),
          );
        }

        children.add(pw.SizedBox(height: 6));
      }
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: children,
    );
  }

  // ======================================================
  // UI
  // ======================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Delivery report – $_dateStr"),
        actions: [
          IconButton(
            icon: const Icon(Icons.email),
            tooltip: 'Email report',
            onPressed: _emailReport,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: 'Download PDF',
            onPressed: _exportPdf,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: "Filter by client name...",
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text("Detailed View"),
                  selected: _view == _ReportView.detailed,
                  onSelected: (_) =>
                      setState(() => _view = _ReportView.detailed),
                ),
                const SizedBox(width: 12),
                ChoiceChip(
                  label: const Text("Compact Table View"),
                  selected: _view == _ReportView.compact,
                  onSelected: (_) =>
                      setState(() => _view = _ReportView.compact),
                ),
                const SizedBox(width: 12),
                ChoiceChip(
                  label: const Text("Meal Set View"),
                  selected: _view == _ReportView.mealSets,
                  onSelected: (_) =>
                      setState(() => _view = _ReportView.mealSets),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _view == _ReportView.detailed
                ? _buildDetailedListView()
                : _view == _ReportView.compact
                ? _buildCompactTableView()
                : _buildMealSetView(),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // MEAL SET VIEW
  // ======================================================
  Widget _buildMealSetView() {
    final groups = _mealSetGroups;

    if (groups.isEmpty) {
      return const Center(
        child: Text("No meal sets found for the current filter."),
      );
    }

    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (_, i) {
        final g = groups[i];
        final setNo = i + 1;

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Set $setNo — ${g.clients.length} clients",
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text("M1: ${_mealLineText(1, g.meals[1] ?? const [])}"),
                Text("M2: ${_mealLineText(2, g.meals[2] ?? const [])}"),
                Text("M3: ${_mealLineText(3, g.meals[3] ?? const [])}"),
                Text("M4: ${_mealLineText(4, g.meals[4] ?? const [])}"),
                const SizedBox(height: 10),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: g.clients.map((c) {
                    final chip = Chip(
                      label: Text(c.name),
                      avatar: c.hasNotes
                          ? const Icon(Icons.info_outline, size: 16)
                          : null,
                      backgroundColor: c.hasNotes
                          ? Colors.orange.shade50
                          : null,
                    );

                    if (!c.hasNotes) return chip;

                    return Tooltip(message: c.notes, child: chip);
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ======================================================
  // DETAILED VIEW
  // ======================================================
  Widget _buildDetailedListView() {
    return ListView.builder(
      itemCount: _filtered.length,
      itemBuilder: (_, i) => _clientCard(_filtered[i]),
    );
  }

  // ======================================================
  // COMPACT TABLE VIEW
  // ======================================================
  Widget _buildCompactTableView() {
    return ListView.builder(
      itemCount: _filtered.length,
      itemBuilder: (_, i) {
        final row = _filtered[i];
        final client = row['client'] as Map<String, dynamic>;
        final meals = row['meals'] as Map?;

        String mealCell(int mealNum) {
          if (meals == null) return "-";
          final meal = meals[mealNum];
          if (meal == null) return "-";

          final dishes = meal.dishes as List;
          if (dishes.isEmpty) return "-";

          return dishes
              .map((d) {
                final dish = _dishById(d.dishId.toString());
                final name = (dish?['name'] ?? "Unnamed").toString();

                final presetRaw = d.preset.toString();
                final preset = _isNormalPreset(presetRaw)
                    ? ""
                    : " (${presetRaw.trim()})";

                return "$name ×${d.servings}$preset";
              })
              .join("\n");
        }

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 160,
                  child: Text(
                    (client['full_name'] ?? "").toString(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(mealCell(1))),
                Expanded(child: Text(mealCell(2))),
                Expanded(child: Text(mealCell(3))),
                Expanded(child: Text(mealCell(4))),
              ],
            ),
          ),
        );
      },
    );
  }

  // ======================================================
  // CLIENT CARD (DETAILED UI)
  // ======================================================
  Widget _clientCard(Map<String, dynamic> row) {
    final client = row['client'] as Map<String, dynamic>;
    final meals = row['meals'] as Map?;
    final notes = (row['notes'] ?? "").toString();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (client['full_name'] ?? "").toString(),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text("Date: $_dateStr"),
            if (notes.trim().isNotEmpty)
              Text(
                "Client notes: $notes",
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            const SizedBox(height: 6),
            if (meals != null)
              ...[1, 2, 3, 4].map((meal) {
                final m = meals[meal];
                if (m == null) return const SizedBox.shrink();

                final dishes = m.dishes as List;
                if (dishes.isEmpty) return const SizedBox.shrink();

                final label = (meal == 4) ? "Snack / Other" : "Meal $meal";

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    ...dishes.map((d) {
                      final dish = _dishById(d.dishId.toString());
                      final name = (dish?['name'] ?? "Unnamed").toString();
                      final preset = d.preset.toString().trim();

                      return Padding(
                        padding: const EdgeInsets.only(left: 12, top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("• $name ×${d.servings}"),
                            if (!_isNormalPreset(preset))
                              Text(
                                "Note: $preset",
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.deepPurple,
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }
}
