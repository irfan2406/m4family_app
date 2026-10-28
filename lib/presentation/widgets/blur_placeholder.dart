import 'package:flutter/widgets.dart';
import 'package:flutter_blurhash/flutter_blurhash.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';

/// The backend's blurred preview of the picture at [url] (its original URL),
/// shown while the picture itself downloads — or [orElse] when there is none.
///
/// Fills its frame the way an empty `Container` does (the image widgets'
/// default placeholder), so it can stand in for any of them. The image's own
/// `width`/`height` do not reach its placeholder, so pass the ones it is drawn
/// at ([width], [height]) where the frame alone would not size it — e.g. a
/// fixed-height picture in a column. Only for a picture drawn with
/// [BoxFit.cover]: a contained PNG is usually a transparent logo, and a
/// blurred rectangle behind it would look wrong.
///
/// Pair it with `fadeOutDuration: Duration.zero` so the preview is gone the
/// moment the picture paints.
Widget blurPlaceholder(
  String url, {
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
  Widget? orElse,
}) {
  final hash = fit == BoxFit.cover ? imageBlurhash(url) : null;
  if (hash == null || !validateBlurhash(hash)) return orElse ?? Container();
  return Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      image: DecorationImage(image: BlurHashImage(hash), fit: BoxFit.cover),
    ),
  );
}
