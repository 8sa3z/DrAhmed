import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/errors.dart';
import '../data/repositories.dart';
import '../models/models.dart';

/// بحث سريع بالاسم أو رقم الهاتف أو رقم الملف من أي صفحة
Future<void> openGlobalSearch(BuildContext context) async {
  final p = await showDialog<Patient>(
    context: context,
    builder: (_) => const PatientPickerDialog(title: 'بحث عن مريض'),
  );
  if (p != null && context.mounted) context.push('/patients/${p.id}');
}

class PatientPickerDialog extends StatefulWidget {
  const PatientPickerDialog({super.key, this.title = 'اختر المريض'});
  final String title;
  @override
  State<PatientPickerDialog> createState() => _PatientPickerDialogState();
}

class _PatientPickerDialogState extends State<PatientPickerDialog> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Patient> _results = [];
  bool _loading = false;
  String? _error;

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(v));
  }

  Future<void> _search(String v) async {
    if (v.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await PatientsRepo.search(v);
      if (mounted && _ctrl.text == v) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 48, 16, 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                onChanged: _onChanged,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  if (_results.length == 1) Navigator.pop(context, _results.first);
                },
                decoration: InputDecoration(
                  hintText: '${widget.title}: الاسم أو رقم الهاتف أو رقم الملف',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: TextStyle(color: t.colorScheme.error)),
              ),
            Flexible(
              child: _results.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _ctrl.text.isEmpty ? 'اكتب للبحث' : (_loading ? '' : 'لا توجد نتائج'),
                        style: TextStyle(color: t.colorScheme.outline),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = _results[i];
                        return ListTile(
                          leading: CircleAvatar(child: Text(p.fullName.characters.first)),
                          title: Text(p.fullName),
                          subtitle: Text('ملف ${p.fileNo} · ${p.phone} · ${TreatmentStage.name(p.stage)}'),
                          onTap: () => Navigator.pop(context, p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
