// ======================================================
// DELIVERY REPORT PAGE — SEARCHABLE + PDF EXPORT + 2 VIEWS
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
  bool _compactMode = false; // ⭐ toggle views
  String? _selectedEmailPreset;

  // ✅ Saved recipients
  static const String _emailPrefsKey = 'delivery_report_recipients_v1';
  String _savedRecipientsRaw = '';

  @override
  void initState() {
    super.initState();
    _loadSavedRecipients();
    // ⭐ Default email preset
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

  Future<Uint8List> _buildPdfBytes() async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            'Delivery Report – $_dateStr',
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 16),
          ..._filtered.map(_buildClientBlockPdf),
        ],
      ),
    );

    return pdf.save();
  }

  // ======================================================
  // PDF EXPORT (WEB SAFE)
  // ======================================================
  Future<void> _exportPdf() async {
    final bytes = await _buildPdfBytes();

    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    html.AnchorElement(href: url)
      ..download = "delivery-report-$_dateStr.pdf"
      ..click();

    html.Url.revokeObjectUrl(url);
  }

  Future<void> _emailReport() async {
    final toCtrl = TextEditingController(text: _savedRecipientsRaw);
    final subjectCtrl = TextEditingController(
      text: 'Delivery Report – $_dateStr',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Email delivery report'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ⭐ EMAIL PRESET BUTTONS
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

    // Progress UI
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
          'to': to, // list of emails
          'dateStr': _dateStr,
          'subject': subjectCtrl.text.trim(),
          'pdfBase64': pdfBase64,
        },
      );

      // Close progress dialog
      if (mounted) Navigator.pop(context);

      if (res.status != 200) {
        _toast('Email failed (status ${res.status}): ${res.data}');
        return;
      }

      _toast('Email sent ✅');
      setState(() {
        _selectedEmailPreset = null;
      });
    } catch (e) {
      // Close progress dialog
      if (mounted) Navigator.pop(context);
      _toast('Email failed: $e');
    }
  }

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
          final dish = _dishById(d.dishId);
          final name = (dish?['name'] ?? "Unnamed").toString();
          final preset = d.preset.toString().trim().isEmpty
              ? ""
              : " (${d.preset})";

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
          // SEARCH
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

          // VIEW MODE SWITCH
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text("Detailed View"),
                  selected: !_compactMode,
                  onSelected: (v) => setState(() => _compactMode = false),
                ),
                const SizedBox(width: 12),
                ChoiceChip(
                  label: const Text("Compact Table View"),
                  selected: _compactMode,
                  onSelected: (v) => setState(() => _compactMode = true),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // MAIN VIEW
          Expanded(
            child: _compactMode
                ? _buildCompactTableView()
                : _buildDetailedListView(),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // DETAILED VIEW (your original card layout)
  // ======================================================
  Widget _buildDetailedListView() {
    return ListView.builder(
      itemCount: _filtered.length,
      itemBuilder: (_, i) => _clientCard(_filtered[i]),
    );
  }

  // ======================================================
  // COMPACT TABLE VIEW (NEW)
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
                final dish = _dishById(d.dishId);
                final name = (dish?['name'] ?? "Unnamed").toString();
                final preset = d.preset.toString().trim().isEmpty
                    ? ""
                    : " (${d.preset})";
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
                // Client Name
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
  // ORIGINAL CLIENT CARD (unchanged)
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
                      final dish = _dishById(d.dishId);
                      final name = (dish?['name'] ?? "Unnamed").toString();
                      final preset = d.preset.toString();
                      return Padding(
                        padding: const EdgeInsets.only(left: 12, top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("• $name ×${d.servings}"),
                            if (preset.trim().isNotEmpty)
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
