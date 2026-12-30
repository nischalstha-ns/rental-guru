import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Bounds Flutter's in-memory image cache so a long property-browsing
/// session on a low-RAM phone cannot grow without limit. Call once at
/// startup (done in `RentalApp`). 100 images / 50 MB is generous for
/// listing thumbnails while staying safe on 2 GB devices.
bool _imageCacheConfigured = false;
void configureImageCache() {
  if (_imageCacheConfigured) return;
  _imageCacheConfigured = true;
  PaintingBinding.instance.imageCache
    ..maximumSize = 100
    ..maximumSizeBytes = 50 * 1024 * 1024;
}

/// Network image with disk+memory caching, downscaled decoding, a plain
/// placeholder, an honest error tile, and a screen-reader label.
///
/// Decoding is capped at the displayed size (times device pixel ratio,
/// max 1600px wide) instead of the camera-original size — the single
/// biggest scroll-jank/memory win for property photos. Use this instead
/// of raw `Image.network` / `CachedNetworkImage` so every photo behaves
/// the same. (Existing screens still showing bundled asset photos are
/// unaffected; swap them to this when they load real remote photos.)
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.borderRadius,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// What a screen reader should say, e.g. "Photo of 2-room flat in Baneshwor".
  /// Null = decorative (excluded from semantics).
  final String? semanticLabel;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final memWidth =
        width == null ? 1600 : (width! * dpr).round().clamp(1, 1600);

    Widget placeholder(Color bg, IconData icon) => Container(
          width: width,
          height: height,
          color: bg,
          alignment: Alignment.center,
          child: Icon(icon, color: cs.onSurfaceVariant, size: 28),
        );

    Widget image = CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: memWidth,
      filterQuality: FilterQuality.medium,
      fadeInDuration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      fadeOutDuration: Duration.zero,
      placeholder: (_, __) =>
          placeholder(cs.surfaceContainerHigh, Icons.image_outlined),
      errorWidget: (_, __, ___) =>
          placeholder(cs.surfaceContainerHigh, Icons.broken_image_outlined),
    );
    if (borderRadius != null) {
      image = ClipRRect(borderRadius: borderRadius!, child: image);
    }
    if (semanticLabel == null) return ExcludeSemantics(child: image);
    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(child: image),
    );
  }
}
