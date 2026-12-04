import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/format.dart';
import '../core/image_processing.dart';
import '../core/providers.dart';
import '../models/media.dart';

const mediaBucket = 'patient-media';
const _signedUrlSeconds = 3600; // روابط مؤقتة لمدة ساعة

final patientMediaProvider = FutureProvider.autoDispose.family<List<PatientMedia>, String>((ref, pid) async {
  ref.watch(mediaTickProvider);
  final rows = await supa
      .from('media_details')
      .select()
      .eq('patient_id', pid)
      .order('taken_on', ascending: false)
      .order('created_at', ascending: false);
  return rows.map(PatientMedia.fromJson).toList();
});

/// روابط مؤقتة للصور المصغرة لكل صور المريض دفعة واحدة
final mediaThumbUrlsProvider = FutureProvider.autoDispose.family<Map<String, String>, String>((ref, pid) async {
  final media = await ref.watch(patientMediaProvider(pid).future);
  if (media.isEmpty) return {};
  final signed = await supa.storage
      .from(mediaBucket)
      .createSignedUrls(media.map((m) => m.thumbPath).toList(), _signedUrlSeconds);
  return {for (final s in signed) s.path: s.signedUrl};
});

/// رابط مؤقت للنسخة التشخيصية (عند فتح الصورة)
final mediaFullUrlProvider = FutureProvider.autoDispose.family<String, String>((ref, path) async {
  return supa.storage.from(mediaBucket).createSignedUrl(path, _signedUrlSeconds);
});

String _uuidV4() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class MediaRepo {
  /// الطبيب يختار الصورة تطلع للمريض كـ«قبل» أو «بعد»، أو null حتى يخفيها
  static Future<void> setPortalRole(String mediaId, String? role) =>
      supa.rpc('set_media_portal_role', params: {'p_media_id': mediaId, 'p_role': role});

  static Future<void> upload({
    required String patientId,
    required Uint8List bytes,
    required MediaKind kind,
    required int stage,
    required DateTime takenOn,
    String? sessionId,
    String? notes,
  }) async {
    final p = await ImageProcessing.process(bytes);
    final id = _uuidV4();
    final full = '$patientId/$id.jpg';
    final thumb = '$patientId/thumbs/$id.jpg';
    final store = supa.storage.from(mediaBucket);
    const opts = FileOptions(contentType: 'image/jpeg', upsert: false, cacheControl: '3600');
    await store.uploadBinary(full, p.full, fileOptions: opts);
    try {
      await store.uploadBinary(thumb, p.thumb, fileOptions: opts);
      await supa.from('patient_media').insert({
        'id': id,
        'patient_id': patientId,
        'session_id': sessionId,
        'kind': kind.db,
        'stage': stage,
        'taken_on': Fmt.dbDate(takenOn),
        'storage_path': full,
        'thumb_path': thumb,
        'width': p.width,
        'height': p.height,
        'size_bytes': p.full.length,
        'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
      });
    } catch (_) {
      // تنظيف الملفات إذا فشل الحفظ
      try {
        await store.remove([full, thumb]);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> delete(PatientMedia m) async {
    await supa.from('patient_media').delete().eq('id', m.id);
    await supa.storage.from(mediaBucket).remove([m.storagePath, m.thumbPath]);
  }

  static Future<void> update(PatientMedia m, {required MediaKind kind, String? sessionId, String? notes}) =>
      supa.from('patient_media').update({'kind': kind.db, 'session_id': sessionId, 'notes': notes}).eq('id', m.id);
}
