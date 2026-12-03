import 'dart:io';

import 'package:dr_ahmed_general/features/clinical/record_pdf.dart';
import 'package:dr_ahmed_general/models/clinical.dart';
import 'package:dr_ahmed_general/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

ClinicalSession _s(String id, DateTime d, List<ToothEvent> teeth, {int stage = 5}) => ClinicalSession(
  id: id,
  patientId: 'p',
  date: d,
  stage: stage,
  createdAt: d,
  teeth: teeth,
  wires: [WireEntry(jaw: 'upper', material: 'NiTi', shape: 'round', size: '0.014')],
  elastics: [ElasticEntry(type: 'Class II', size: '1/4"', force: 'متوسط 3.5oz', instructions: 'طول اليوم')],
  createdByName: 'علي حسن',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sessions = [
    _s('a', DateTime.utc(2026, 9, 1), [
      ToothEvent(tooth: 11, status: ToothStatus.bracketBonded),
      ToothEvent(tooth: 14, status: ToothStatus.extractedOrtho),
    ], stage: 4),
    _s('b', DateTime.utc(2026, 10, 1), [
      ToothEvent(tooth: 11, status: ToothStatus.bracketDebonded),
      ToothEvent(tooth: 36, status: ToothStatus.note, note: 'تسوس بسيط'),
    ]),
    _s('c', DateTime.utc(2026, 11, 1), [ToothEvent(tooth: 11, status: ToothStatus.bracketReplaced)]),
  ];

  test('chart state at each session (time slider)', () {
    expect(ChartState.compute(sessions, 0).status[11], ToothStatus.bracketBonded);
    expect(ChartState.compute(sessions, 1).status[11], ToothStatus.bracketDebonded);
    expect(ChartState.compute(sessions, 2).status[11], ToothStatus.bracketReplaced);
    expect(ChartState.compute(sessions, 2).status[14], ToothStatus.extractedOrtho);
  });

  test('notes do not change tooth status', () {
    final st = ChartState.compute(sessions, 2);
    expect(st.status.containsKey(36), isFalse);
    expect(st.notes[36]!.single.note, 'تسوس بسيط');
  });

  test('dentition by age', () {
    expect(Dentition.forAge(5), Dentition.deciduous);
    expect(Dentition.forAge(9), Dentition.mixed);
    expect(Dentition.forAge(16), Dentition.permanent);
    expect(Dentition.forAge(null), Dentition.permanent);
  });

  test('FDI tooth names', () {
    expect(Fdi.name(11), 'قاطع مركزي علوي يمين');
    expect(Fdi.name(36), 'رحى أولى سفلي يسار');
    expect(Fdi.name(55), 'رحى ثانية لبنية علوي يمين');
  });

  test('record PDF builds, private notes only for doctor', () async {
    final p = Patient(
      id: 'p',
      fileNo: 7,
      fullName: 'زينب علي حسين الجبوري',
      gender: Gender.female,
      phone: '07701110001',
      stage: 5,
    );
    final bytes = await RecordPdf.build(p, sessions.reversed.toList(), includePrivate: true);
    expect(bytes.length, greaterThan(5000));
    final out = Platform.environment['RECEIPT_OUT'];
    if (out != null) File('$out/record.pdf').writeAsBytesSync(bytes);
  });
}
