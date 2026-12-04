import 'package:flutter/material.dart';

import '../core/format.dart';

enum MediaGroup {
  intraoral('داخل الفم', Icons.mood),
  face('الوجه', Icons.face_retouching_natural),
  xray('الأشعة', Icons.monitor_heart_outlined),
  other('أخرى', Icons.image_outlined);

  const MediaGroup(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum MediaKind {
  intraoralFront('intraoral_front', 'أمامية داخل الفم', MediaGroup.intraoral),
  intraoralRight('intraoral_right', 'جانبية يمين', MediaGroup.intraoral),
  intraoralLeft('intraoral_left', 'جانبية يسار', MediaGroup.intraoral),
  intraoralUpper('intraoral_upper', 'إطباقية علوية', MediaGroup.intraoral),
  intraoralLower('intraoral_lower', 'إطباقية سفلية', MediaGroup.intraoral),
  faceFront('face_front', 'الوجه أمامية', MediaGroup.face),
  faceProfile('face_profile', 'الوجه جانبية', MediaGroup.face),
  faceSmile('face_smile', 'الابتسامة', MediaGroup.face),
  xrayPanoramic('xray_panoramic', 'أشعة بانوراما', MediaGroup.xray),
  xrayCeph('xray_ceph', 'أشعة سيفالومترك', MediaGroup.xray),
  other('other', 'أخرى', MediaGroup.other);

  const MediaKind(this.db, this.label, this.group);
  final String db;
  final String label;
  final MediaGroup group;

  static MediaKind parse(String s) => MediaKind.values.firstWhere((e) => e.db == s);
  bool get isXray => group == MediaGroup.xray;
}

class PatientMedia {
  PatientMedia({
    required this.id,
    required this.patientId,
    required this.kind,
    required this.stage,
    required this.takenOn,
    required this.storagePath,
    required this.thumbPath,
    required this.createdAt,
    this.sessionId,
    this.sessionDate,
    this.width,
    this.height,
    this.sizeBytes,
    this.notes,
    this.createdByName,
    this.portalRole,
  });

  final String id;
  final String patientId;
  final MediaKind kind;
  final int stage;
  final DateTime takenOn;
  final String storagePath;
  final String thumbPath;
  final DateTime createdAt;
  final String? sessionId;
  final DateTime? sessionDate;
  final int? width;
  final int? height;
  final int? sizeBytes;
  final String? notes;
  final String? createdByName;

  /// تظهر للمريض بصفحته: 'before' / 'after' / null (مخفية)
  final String? portalRole;

  factory PatientMedia.fromJson(Map<String, dynamic> j) => PatientMedia(
    id: j['id'] as String,
    patientId: j['patient_id'] as String,
    kind: MediaKind.parse(j['kind'] as String),
    stage: (j['stage'] as num).toInt(),
    takenOn: Baghdad.parseDate(j['taken_on'] as String),
    storagePath: j['storage_path'] as String,
    thumbPath: j['thumb_path'] as String,
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    sessionId: j['session_id'] as String?,
    sessionDate: j['session_date'] == null ? null : Baghdad.parseDate(j['session_date'] as String),
    width: (j['width'] as num?)?.toInt(),
    height: (j['height'] as num?)?.toInt(),
    sizeBytes: (j['size_bytes'] as num?)?.toInt(),
    notes: j['notes'] as String?,
    createdByName: j['created_by_name'] as String?,
    portalRole: j['portal_role'] as String?,
  );

  PatientMedia withPortalRole(String? role) => PatientMedia(
    id: id,
    patientId: patientId,
    kind: kind,
    stage: stage,
    takenOn: takenOn,
    storagePath: storagePath,
    thumbPath: thumbPath,
    createdAt: createdAt,
    sessionId: sessionId,
    sessionDate: sessionDate,
    width: width,
    height: height,
    sizeBytes: sizeBytes,
    notes: notes,
    createdByName: createdByName,
    portalRole: role,
  );

  String? get portalLabel => switch (portalRole) {
    'before' => 'قبل',
    'after' => 'بعد',
    _ => null,
  };

  String get sizeLabel {
    final b = sizeBytes ?? 0;
    if (b >= 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(b / 1024).round()} KB';
  }
}
