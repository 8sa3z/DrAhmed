import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

class PatientFormScreen extends ConsumerStatefulWidget {
  const PatientFormScreen({super.key, this.patientId});
  final String? patientId;
  @override
  ConsumerState<PatientFormScreen> createState() => _PatientFormScreenState();
}

class _PatientFormScreenState extends ConsumerState<PatientFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _phone = TextEditingController();
  final _guardian = TextEditingController();
  final _address = TextEditingController();
  String? _source;
  static const _sources = [
    'انستغرام',
    'فيسبوك',
    'تيك توك',
    'توصية مريض',
    'قريب أو صديق',
    'كوكل',
    'مرّ من العيادة',
    'أخرى',
  ];
  final _medical = TextEditingController();
  Gender? _gender;
  int _stage = TreatmentStage.firstId;
  bool _loaded = false;
  bool _busy = false;

  bool get _isEdit => widget.patientId != null;

  void _fill(Patient p) {
    _name.text = p.fullName;
    _age.text = p.age?.toString() ?? '';
    _phone.text = p.phone;
    _guardian.text = p.guardianPhone ?? '';
    _address.text = p.address ?? '';
    _source = p.referralSource;
    _medical.text = p.medicalNotes ?? '';
    _gender = p.gender;
    _stage = p.stage;
    _loaded = true;
  }

  int? get _ageValue => int.tryParse(Fmt.toWesternDigits(_age.text.trim()));

  String? _phoneValidator(String? v, {bool required = true}) {
    final s = Fmt.toWesternDigits((v ?? '').trim()).replaceAll(RegExp(r'[\s-]'), '');
    if (s.isEmpty) return required ? 'مطلوب' : null;
    if (!RegExp(r'^\+?[0-9]{8,15}$').hasMatch(s)) return 'رقم غير صالح';
    return null;
  }

  String _cleanPhone(String v) => Fmt.toWesternDigits(v.trim()).replaceAll(RegExp(r'[\s-]'), '');

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_gender == null) {
      showSnack(context, 'اختر الجنس', error: true);
      return;
    }
    setState(() => _busy = true);
    final age = _ageValue;
    final data = {
      'full_name': _name.text.trim(),
      'birth_year': age == null ? null : Baghdad.today().year - age,
      'gender': _gender!.name,
      'phone': _cleanPhone(_phone.text),
      'guardian_phone': _guardian.text.trim().isEmpty ? null : _cleanPhone(_guardian.text),
      'address': _address.text.trim().isEmpty ? null : _address.text.trim(),
      'referral_source': _source,
      'medical_notes': _medical.text.trim().isEmpty ? null : _medical.text.trim(),
      'stage': _stage,
    };
    try {
      final id = await PatientsRepo.save(widget.patientId, data);
      if (!mounted) return;
      showSnack(context, _isEdit ? 'تم حفظ التعديلات' : 'تمت إضافة المريض');
      if (_isEdit) {
        context.pop();
      } else {
        context.pushReplacement('/patients/$id');
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit && !_loaded) {
      final async = ref.watch(patientProvider(widget.patientId!));
      return async.when(
        loading: () => const Scaffold(body: LoadingView()),
        error: (e, _) => Scaffold(
          appBar: AppBar(),
          body: ErrorView(error: e),
        ),
        data: (p) {
          _fill(p);
          return _buildForm(context);
        },
      );
    }
    return _buildForm(context);
  }

  Widget _buildForm(BuildContext context) {
    final minor = (_ageValue ?? 99) < 18;
    final digitsOnly = [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]'))];
    final phoneChars = [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩+\s-]'))];

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'تعديل بيانات المريض' : 'مريض جديد')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PageBody(
              maxWidth: 760,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionCard(
                    title: 'البيانات الشخصية',
                    icon: Icons.badge_outlined,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _name,
                          decoration: const InputDecoration(labelText: 'الاسم الثلاثي *'),
                          textInputAction: TextInputAction.next,
                          validator: (v) =>
                              (v ?? '').trim().split(RegExp(r'\s+')).length < 3 ? 'أدخل الاسم الثلاثي' : null,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _age,
                                keyboardType: TextInputType.number,
                                inputFormatters: digitsOnly,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'العمر', suffixText: 'سنة'),
                                validator: (v) {
                                  if ((v ?? '').isEmpty) return null;
                                  final a = _ageValue;
                                  return a == null || a < 3 || a > 100 ? 'عمر غير صالح' : null;
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: SegmentedButton<Gender>(
                                emptySelectionAllowed: true,
                                segments: [
                                  for (final g in Gender.values) ButtonSegment(value: g, label: Text(g.label)),
                                ],
                                selected: {?_gender},
                                onSelectionChanged: (s) => setState(() => _gender = s.isEmpty ? null : s.first),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          textDirection: TextDirection.ltr,
                          inputFormatters: phoneChars,
                          decoration: const InputDecoration(
                            labelText: 'رقم الهاتف (واتساب) *',
                            hintText: '07XXXXXXXXX',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: _phoneValidator,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _guardian,
                          keyboardType: TextInputType.phone,
                          textDirection: TextDirection.ltr,
                          inputFormatters: phoneChars,
                          decoration: InputDecoration(
                            labelText: minor ? 'رقم ولي الأمر * (المريض قاصر)' : 'رقم ولي الأمر',
                            prefixIcon: const Icon(Icons.family_restroom),
                          ),
                          validator: (v) => _phoneValidator(v, required: minor),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _address,
                          decoration: const InputDecoration(
                            labelText: 'العنوان',
                            prefixIcon: Icon(Icons.place_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          initialValue: _sources.contains(_source) || _source == null ? _source : 'أخرى',
                          decoration: const InputDecoration(
                            labelText: 'شلون سمع بالعيادة؟',
                            prefixIcon: Icon(Icons.campaign_outlined),
                          ),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('غير محدد')),
                            for (final s in _sources) DropdownMenuItem(value: s, child: Text(s)),
                          ],
                          onChanged: (v) => setState(() => _source = v),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _medical,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'ملاحظات طبية',
                            hintText: 'حساسية، أمراض مزمنة، أدوية…',
                            prefixIcon: Icon(Icons.medical_information_outlined),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: 'حالة المريض',
                    icon: Icons.medical_services_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DropdownButtonFormField<int>(
                          initialValue: _stage,
                          decoration: const InputDecoration(labelText: 'مرحلة العلاج'),
                          items: [
                            for (final s in TreatmentStage.optionsFor(_stage))
                              DropdownMenuItem(value: s.id, child: Text(TreatmentStage.label(s.id))),
                          ],
                          onChanged: (v) => setState(() => _stage = v ?? _stage),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ'),
                  ),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
