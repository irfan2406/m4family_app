import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/image_loading_shimmer.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class M4Image extends ConsumerWidget {
  static final Map<String, Uint8List> _base64Cache = {};

  final String? imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? errorWidget;

  /// Always fill the frame with [BoxFit.cover], even for a PNG (which is
  /// otherwise shown whole, as if it were a logo). For the image cards.
  final bool fill;

  /// Which of the backend's small copies to download (see image_variants.dart):
  /// [ImageSize.card] for cards, [ImageSize.thumb] for small tiles. The
  /// default, the 1920 px copy, is never softer than the original as drawn.
  final ImageSize size;

  const M4Image({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
    this.fill = false,
    this.size = ImageSize.large,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (imageUrl == null || imageUrl!.isEmpty) {
      return _buildFallback();
    }

    // Fit by file type when the caller asked for cover: PNG/SVG (logos) are
    // shown in full (contain), JPEG/other (photos) fill the frame (cover).
    final effFit = !fill && fit == BoxFit.cover
        ? fitForMediaUrl(imageUrl!)
        : fit;

    // Check if the URL is a base64 Data URI
    if (imageUrl!.startsWith('data:image/') && imageUrl!.contains('base64,')) {
      try {
        final commaIndex = imageUrl!.indexOf('base64,');
        if (commaIndex != -1) {
          final bytes = _base64Cache.putIfAbsent(imageUrl!, () {
            final base64Str = imageUrl!
                .substring(commaIndex + 7)
                .replaceAll(RegExp(r'\s'), '');
            return base64Decode(base64Str);
          });
          return Image.memory(
            bytes,
            fit: effFit,
            cacheWidth: 1080,
            width: width,
            height: height,
            errorBuilder: (context, error, stackTrace) => _buildFallback(),
          );
        }
      } catch (e) {
        return _buildFallback();
      }
    }

    // Resolve relative URL using ApiClient (e.g. /uploads/media/...)
    final apiClient = ref.read(apiClientProvider);
    final resolvedUrl = apiClient.resolveUrl(imageUrl);

    // Decode at roughly the size we actually paint at rather than the source's
    // full resolution, and skip CachedNetworkImage's default 500ms fade — both
    // are why images appeared late. Falls back to the screen width when this
    // image is sized by its parent (width == null / infinite).
    final media = MediaQuery.maybeOf(context);
    final dpr = media?.devicePixelRatio ?? 2.0;
    final logicalWidth = (width != null && width!.isFinite)
        ? width!
        : (media?.size.width ?? 400.0);
    final memWidth = (logicalWidth * dpr).round().clamp(64, 2048);

    // The backend's small copy when it has one (the original otherwise).
    final sizedUrl = sizedImageUrl(resolvedUrl, size);
    final isCopy = sizedUrl != resolvedUrl;

    return CachedNetworkImage(
      imageUrl: sizedUrl,
      fit: effFit,
      width: width,
      height: height,
      memCacheWidth: memWidth,
      // An original can be many MB; store a downscaled copy on disk so memory
      // stays bounded and repeat views are instant. A small copy is already
      // small (and WebP, which the disk resizer skips anyway).
      maxWidthDiskCache: isCopy ? null : 1600,
      maxHeightDiskCache: isCopy ? null : 1600,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (context, url) =>
          placeholder ??
          blurPlaceholder(
            resolvedUrl,
            fit: effFit,
            width: width,
            height: height,
            orElse: const ImageLoadingShimmer(),
          ),
      errorWidget: (context, url, error) => errorWidget ?? _buildFallback(),
    );
  }

  Widget _buildFallback() {
    return Container(
      width: width,
      height: height,
      color: Colors.white.withOpacity(0.05),
      child: Center(
        child: Icon(
          LucideIcons.image,
          color: Colors.white24,
          size: width != null && width! < 100 ? 24 : 40,
        ),
      ),
    );
  }
}
