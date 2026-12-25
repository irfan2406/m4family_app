import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';

/// The admin's Custom Views › Showcase pictures
/// (`GET /api/content?type=showcase`), on the guest Custom Views screen and,
/// as on the website, under "Opens at allotment" for a signed-in person with
/// no flat yet.
///
/// Each picture is shown as uploaded: full width, 16:9, filling the frame,
/// with no shading and no text over it. The title is optional in the admin
/// and only read out by screen readers.

/// Corner radius of a Showcase picture.
const BorderRadius showcaseRadius = BorderRadius.all(Radius.circular(20));

/// `{title, image}` for every Showcase post that has a picture (a post
/// without one has nothing to show). Untitled posts are kept.
List<Map<String, String>> parseShowcaseItems(
  dynamic body,
  String Function(String) resolveUrl,
) {
  final data = body is Map ? body['data'] : null;
  if (data is! List) return const [];
  final items = <Map<String, String>>[];
  for (final it in data) {
    if (it is! Map) continue;
    final title = (it['title'] ?? '').toString().trim();
    final raw = firstMediaUrl([it['thumbnail'], it['image'], it['coverImage']]);
    if (raw.isEmpty) continue;
    items.add({'title': title, 'image': resolveUrl(raw)});
  }
  return items;
}

/// The Showcase pictures for the signed-in person's role. Dropped when no
/// screen shows them, so each open reads them again.
final customViewsShowcaseProvider =
    FutureProvider.autoDispose<List<Map<String, String>>>((ref) async {
      final api = ref.watch(apiClientProvider);
      final role = (ref.read(authProvider).user?['role'] ?? 'guest')
          .toString()
          .toLowerCase();
      try {
        final res = await api.getContent(
          'showcase',
          role: role.isEmpty ? 'guest' : role,
        );
        return parseShowcaseItems(res.data, api.resolveUrl);
      } catch (_) {
        return const [];
      }
    });

/// One Showcase picture.
class ShowcasePicture extends StatelessWidget {
  const ShowcasePicture({super.key, required this.image, required this.title});

  final String image;

  /// Read out by screen readers; never drawn. Empty = none.
  final String title;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: title.isEmpty ? null : title,
      image: true,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: showcaseRadius,
          boxShadow: [
            BoxShadow(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withValues(alpha: 0.08),
              blurRadius: 25,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: showcaseRadius,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: CachedNetworkImage(
              // The backend's card-size copy (image_variants.dart), as the
              // Content Hub cards use.
              imageUrl: sizedImageUrl(image, ImageSize.card),
              fit: BoxFit.cover,
              memCacheWidth: 1080,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              placeholder: (context, url) => blurPlaceholder(
                image,
                orElse: Container(color: Colors.black12),
              ),
              errorWidget: (context, url, error) =>
                  Container(color: Colors.black12),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Showcase pictures one under another (25 apart), loaded for the
/// signed-in person. Nothing at all while loading or when there are none.
class CustomViewsShowcaseSection extends ConsumerWidget {
  const CustomViewsShowcaseSection({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items =
        ref.watch(customViewsShowcaseProvider).valueOrNull ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
                  padding: EdgeInsets.only(
                    bottom: i == items.length - 1 ? 0 : 25,
                  ),
                  child: ShowcasePicture(
                    image: items[i]['image']!,
                    title: items[i]['title']!,
                  ),
                )
                .animate()
                .fadeIn(delay: (150 * i).ms)
                .scale(begin: const Offset(0.9, 0.9)),
        ],
      ),
    );
  }
}
