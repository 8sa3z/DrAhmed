import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/media_repo.dart';
import '../../models/media.dart';

/// صورة مصغرة برابط مؤقت
class MediaThumb extends ConsumerWidget {
  const MediaThumb({
    super.key,
    required this.media,
    this.size,
    this.onTap,
    this.showLabel = true,
    this.selected = false,
  });
  final PatientMedia media;
  final double? size;
  final VoidCallback? onTap;
  final bool showLabel;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final urls = ref.watch(mediaThumbUrlsProvider(media.patientId)).value;
    final url = urls?[media.thumbPath];
    return Semantics(
      button: onTap != null,
      label: 'صورة ${media.kind.label} بتاريخ ${Fmt.date(media.takenOn)}',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          color: media.kind.isXray ? Colors.black : t.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          shape: selected
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: t.colorScheme.primary, width: 3),
                )
              : null,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (url != null)
                  Image.network(
                    url,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
                  )
                else
                  const Center(
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                if (media.portalLabel != null)
                  PositionedDirectional(
                    top: 5,
                    start: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: media.portalRole == 'after' ? const Color(0xFF08979D) : Colors.black54,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${media.portalLabel} · للمريض',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (showLabel)
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: Text(
                        media.kind.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// صورة كاملة (نسخة التشخيص) برابط مؤقت
class MediaFullImage extends ConsumerWidget {
  const MediaFullImage({super.key, required this.media, this.fit = BoxFit.contain});
  final PatientMedia media;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(mediaFullUrlProvider(media.storagePath));
    final thumbs = ref.watch(mediaThumbUrlsProvider(media.patientId)).value;
    return url.when(
      loading: () => thumbs?[media.thumbPath] != null
          ? Image.network(thumbs![media.thumbPath]!, fit: fit)
          : const Center(child: CircularProgressIndicator()),
      error: (e, _) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)),
      data: (u) => Image.network(
        u,
        fit: fit,
        gaplessPlayback: true,
        loadingBuilder: (c, child, p) => p == null
            ? child
            : (thumbs?[media.thumbPath] != null
                  ? Image.network(thumbs![media.thumbPath]!, fit: fit)
                  : const Center(child: CircularProgressIndicator())),
      ),
    );
  }
}
