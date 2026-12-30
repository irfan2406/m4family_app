import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/network/trusted_roots.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/core/utils/ist_time.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/status_bar_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// A document the admin added to a flat: allotment letter, agreement,
/// receipt… Owners see them on that flat's card in My Properties only.
///
/// Backend (29 Dec 2026): each booking row of `GET /api/user/bookings` and
/// each holding of `GET /api/investor/holdings` carries `documents`, a list
/// of `{name, url, uploadedAt}`, newest first, empty when there are none.
/// `url` may be a server path such as `/uploads/documents/…`.
@immutable
class FlatDocument {
  const FlatDocument({required this.name, required this.url, this.uploadedAt});

  final String name;

  /// As sent; open it through [ApiClient.resolveUrl].
  final String url;

  /// `uploadedAt` as sent (an ISO time, or a bare date).
  final String? uploadedAt;

  /// The documents in [raw] (a row's `documents`), in the server's order.
  /// Anything that is not a list gives none.
  static List<FlatDocument> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final out = <FlatDocument>[];
    for (final d in raw) {
      if (d is Map) {
        final url = _text(d['url'] ?? d['fileUrl']);
        final name = _text(d['name'] ?? d['title'] ?? d['fileName']);
        if (url.isEmpty && name.isEmpty) continue;
        final uploaded = _text(d['uploadedAt'] ?? d['createdAt']);
        out.add(
          FlatDocument(
            name: name.isNotEmpty ? name : _nameFromUrl(url),
            url: url,
            uploadedAt: uploaded.isEmpty ? null : uploaded,
          ),
        );
      } else if (d is String && d.trim().isNotEmpty) {
        out.add(FlatDocument(name: _nameFromUrl(d.trim()), url: d.trim()));
      }
    }
    return out;
  }

  static String _text(Object? v) {
    final s = (v ?? '').toString().trim();
    return s.toLowerCase() == 'null' ? '' : s;
  }

  static String _nameFromUrl(String url) {
    final path = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    final last = path.isEmpty ? '' : Uri.decodeComponent(path.last).trim();
    return last.isEmpty ? 'Document' : last;
  }

  /// The file type from the address, else from the name ("pdf", "jpg"…), or
  /// '' when neither says.
  String get extension {
    String ext(String s) {
      final last = s.split('/').last;
      final dot = last.lastIndexOf('.');
      if (dot <= 0 || dot == last.length - 1) return '';
      final e = last.substring(dot + 1).toLowerCase();
      return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(e) ? e : '';
    }

    final fromUrl = ext(Uri.tryParse(url)?.path ?? url);
    return fromUrl.isNotEmpty ? fromUrl : ext(name);
  }

  /// A picture the app can show itself; anything else (PDFs…) opens in the
  /// phone's own viewer.
  bool get isPicture =>
      const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'}.contains(extension);

  /// "15 Dec 2026" in India time, or null when missing or unreadable.
  String? get dateText {
    final raw = uploadedAt;
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    // A bare date has no time zone to convert.
    final day = raw.length <= 10 ? parsed : istWallClock(parsed);
    return DateFormat('d MMM yyyy').format(day);
  }

  /// The name the file is saved under: the document's name plus the file
  /// type, without characters a file name can't hold.
  String get fileName {
    final safe = name
        .replaceAll(RegExp(r'[^A-Za-z0-9 ._()-]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    var base = safe.isEmpty ? 'M4-Document' : safe;
    final ext = extension;
    if (ext.isNotEmpty && base.toLowerCase().endsWith('.$ext')) {
      base = base.substring(0, base.length - ext.length - 1).trim();
    }
    // Phones refuse file names over 255 bytes; a very long document name is
    // cut, keeping its type.
    if (base.length > maxFileNameLength) {
      base = base.substring(0, maxFileNameLength).trim();
    }
    return ext.isEmpty ? base : '$base.$ext';
  }

  /// The longest saved file name, before the file type.
  static const maxFileNameLength = 100;

  @override
  bool operator ==(Object other) =>
      other is FlatDocument &&
      other.name == name &&
      other.url == url &&
      other.uploadedAt == uploadedAt;

  @override
  int get hashCode => Object.hash(name, url, uploadedAt);
}

/// What a tap on a document does. Tests swap these to record taps.
abstract final class FlatDocumentActions {
  /// Opens [doc]: a picture full screen in the app, anything else in the
  /// phone's viewer.
  static Future<void> Function(BuildContext context, FlatDocument doc) open =
      openFlatDocument;

  /// Saves [doc] on the phone.
  static Future<void> Function(BuildContext context, FlatDocument doc)
  download = downloadFlatDocument;

  @visibleForTesting
  static void reset() {
    open = openFlatDocument;
    download = downloadFlatDocument;
  }
}

/// "Documents (3)", the two newest documents (one line each) and, with more
/// than two, "View all 3 documents", which opens all of them in a sheet. With
/// none: "No docs". Used on the flat cards of My Properties (customer and
/// investor), as on the website.
///
/// When the page reloads (the admin added or removed a document), an open
/// "View all" sheet changes with it.
class FlatDocumentsSection extends StatefulWidget {
  const FlatDocumentsSection({
    super.key,
    required this.documents,
    required this.ink,
    required this.accent,
    this.caps = false,
    this.compact = false,
    this.hideWhenEmpty = false,
    this.sheetSubtitle,
  });

  final List<FlatDocument> documents;

  /// Text colour of the card.
  final Color ink;

  /// Icons, the heading and the button.
  final Color accent;

  /// Words in capitals, for a card whose labels are all capitals.
  final bool caps;

  /// "View all N documents" at the end of the heading line instead of a
  /// button under the list: one line less, for the investor's small cards.
  final bool compact;

  /// Nothing at all when there are no documents (the card says "No docs"
  /// elsewhere). Kept in place rather than removed, so an open sheet still
  /// hears that the last document was removed.
  final bool hideWhenEmpty;

  /// Under the sheet's heading, e.g. the property and unit.
  final String? sheetSubtitle;

  /// How many documents the card lists itself.
  static const previewCount = 2;

  @override
  State<FlatDocumentsSection> createState() => _FlatDocumentsSectionState();
}

class _FlatDocumentsSectionState extends State<FlatDocumentsSection> {
  /// What an open "View all" sheet shows. Not disposed: a sheet may still be
  /// reading it after the card is gone, and it holds no resources.
  late final ValueNotifier<List<FlatDocument>> _live = ValueNotifier(
    widget.documents,
  );

  @override
  void didUpdateWidget(FlatDocumentsSection old) {
    super.didUpdateWidget(old);
    if (listEquals(old.documents, widget.documents)) return;
    // After this frame: the sheet is another page and can't rebuild while
    // this one is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _live.value = widget.documents;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    if (w.hideWhenEmpty && w.documents.isEmpty) return const SizedBox.shrink();
    return _FlatDocumentsView(
      documents: w.documents,
      live: _live,
      ink: w.ink,
      accent: w.accent,
      caps: w.caps,
      compact: w.compact,
      sheetSubtitle: w.sheetSubtitle,
    );
  }
}

class _FlatDocumentsView extends StatelessWidget {
  const _FlatDocumentsView({
    required this.documents,
    required this.live,
    required this.ink,
    required this.accent,
    required this.caps,
    required this.compact,
    required this.sheetSubtitle,
  });

  final List<FlatDocument> documents;

  /// The same documents, kept current for an open sheet.
  final ValueListenable<List<FlatDocument>> live;

  /// Text colour of the card.
  final Color ink;

  /// Icons, the heading and the button.
  final Color accent;

  /// Words in capitals, for a card whose labels are all capitals.
  final bool caps;

  /// "View all N documents" at the end of the heading line instead of a
  /// button under the list: one line less, for the investor's small cards.
  final bool compact;

  /// Under the sheet's heading, e.g. the property and unit.
  final String? sheetSubtitle;

  static const previewCount = FlatDocumentsSection.previewCount;

  String _t(String s) => caps ? s.toUpperCase() : s;

  void _viewAll(BuildContext context) =>
      showFlatDocumentsSheet(context, live, subtitle: sheetSubtitle);

  /// "View all N documents ›" as a link, for the heading line ([compact]).
  Widget _viewAllLink(BuildContext context, int count) => MinTapArea(
    label: 'View all $count documents',
    onTap: () => _viewAll(context),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'View all $count documents',
              maxLines: 1,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        Icon(LucideIcons.chevronRight, size: 15, color: accent),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final count = documents.length;
    final more = count > previewCount;
    final heading = caps
        ? GoogleFonts.inter(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: accent,
            letterSpacing: 1.1,
          )
        : GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: ink.withValues(alpha: 0.65),
          );

    final title = Text(
      _t(count == 0 ? 'Documents' : 'Documents ($count)'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: heading,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(LucideIcons.folderOpen, size: caps ? 12 : 13, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: compact && more
                  // The heading at the left, View all at the right edge; on
                  // a narrow line or with large text, View all shrinks.
                  ? LayoutBuilder(
                      builder: (context, c) => Row(
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: c.maxWidth * 0.45,
                            ),
                            child: title,
                          ),
                          const Spacer(),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: c.maxWidth * 0.55 - 8,
                            ),
                            child: _viewAllLink(context, count),
                          ),
                        ],
                      ),
                    )
                  : title,
            ),
            if (count == 0)
              Text(
                _t('No docs'),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ink.withValues(alpha: 0.45),
                  letterSpacing: caps ? 0.6 : 0,
                ),
              ),
          ],
        ),
        if (count > 0 && !(compact && more)) const SizedBox(height: 2),
        for (final doc in documents.take(previewCount))
          FlatDocumentRow(doc: doc, ink: ink, accent: accent),
        if (more && !compact) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 40,
            child: OutlinedButton(
              onPressed: () => _viewAll(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: accent.withValues(alpha: 0.35)),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _t('View all $count documents'),
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    fontSize: caps ? 11 : 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: caps ? 1 : 0,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "No docs" as a small tag, for a card with no room for a Documents line
/// (the investor's, beside the status pill).
class NoDocumentsTag extends StatelessWidget {
  const NoDocumentsTag({super.key, required this.ink, required this.accent});

  final Color ink;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Documents: none yet',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.folderOpen, size: 11, color: accent),
            const SizedBox(width: 4),
            Text(
              'No docs',
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: ink.withValues(alpha: 0.6),
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One document: type icon, name (tap opens it) and a download button.
/// On the card the name stays on one line; in the sheet ([full]) it is shown
/// whole, with its date under it.
class FlatDocumentRow extends StatelessWidget {
  const FlatDocumentRow({
    super.key,
    required this.doc,
    required this.ink,
    required this.accent,
    this.full = false,
  });

  final FlatDocument doc;
  final Color ink;
  final Color accent;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final date = full ? doc.dateText : null;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => FlatDocumentActions.open(context, doc),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: full ? 6 : 0),
          child: Row(
            children: [
              Container(
                width: full ? 34 : 28,
                height: full ? 34 : 28,
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  doc.isPicture ? LucideIcons.image : LucideIcons.fileText,
                  size: full ? 16 : 14,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      doc.name,
                      maxLines: full ? null : 1,
                      overflow: full ? null : TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: full ? 14 : 13,
                        fontWeight: FontWeight.w600,
                        color: ink,
                        height: 1.3,
                      ),
                    ),
                    if (date != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        date,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: ink.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              MinTapArea(
                label: 'Download ${doc.name}',
                onTap: () => FlatDocumentActions.download(context, doc),
                child: Icon(LucideIcons.download, size: 17, color: accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every document of a flat in a scrolling sheet: full names and dates
/// (none for a document sent without one). Follows [live], so a document the
/// admin removes leaves the open sheet too.
Future<void> showFlatDocumentsSheet(
  BuildContext context,
  ValueListenable<List<FlatDocument>> live, {
  String? subtitle,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final ink = isDark ? Colors.white : M4Theme.deepGreen;
  final accent = isDark ? M4Theme.taglineAccent : M4Theme.figmaBody;
  final bg = isDark ? const Color(0xFF141B3A) : M4Theme.cream;
  return showM4Sheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.of(sheetContext).size.height * 0.8;
      return ValueListenableBuilder<List<FlatDocument>>(
        valueListenable: live,
        builder: (_, documents, _) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              documents.isEmpty
                                  ? 'Documents'
                                  : 'Documents (${documents.length})',
                              style: GoogleFonts.gelasio(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                            if ((subtitle ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: ink.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: Icon(
                          LucideIcons.x,
                          size: 20,
                          color: ink.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: ink.withValues(alpha: 0.08)),
                // The admin removed the last one while the sheet was open.
                if (documents.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                    child: Text(
                      'No docs',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: ink.withValues(alpha: 0.5),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 8, 12, 16),
                      itemCount: documents.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: ink.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (_, i) => FlatDocumentRow(
                        doc: documents[i],
                        ink: ink,
                        accent: accent,
                        full: true,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

ApiClient _api(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(apiClientProvider);

void _toast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error
            ? const Color(0xFFC65B46)
            : const Color(0xFF163A2C),
      ),
    );
}

/// Opens [doc]: a picture full screen inside the app, anything else (PDFs…)
/// in the phone's own viewer.
Future<void> openFlatDocument(BuildContext context, FlatDocument doc) async {
  final url = _api(context).resolveUrl(doc.url);
  final uri = url.isEmpty ? null : Uri.tryParse(url);
  if (uri == null) {
    _toast(context, 'This file is not available yet.', error: true);
    return;
  }
  if (doc.isPicture) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _PictureViewer(url: url, doc: doc),
      ),
    );
    return;
  }
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('Could not open document: $e');
  }
  if (!opened && context.mounted) {
    _toast(context, 'Could not open the file. Please try again.', error: true);
  }
}

const MethodChannel _downloadChannel = MethodChannel('m4/download');
final Set<String> _downloading = {};

/// Saves [doc] on the phone, like the property brochures: Android's own
/// downloader (its notification shows progress and opens the file), else the
/// app's own folder with an OPEN button that hands the file on.
Future<void> downloadFlatDocument(
  BuildContext context,
  FlatDocument doc,
) async {
  final api = _api(context);
  final url = api.resolveUrl(doc.url);
  if (url.isEmpty) {
    _toast(context, 'This file is not available yet.', error: true);
    return;
  }
  if (!_downloading.add(url)) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    // Android 7.0's system downloader cannot open our servers (see
    // TrustedRoots), so there the app downloads the file itself, below.
    final useSystemDownloader =
        Platform.isAndroid && await TrustedRoots.systemTrustsOurServers();
    if (useSystemDownloader) {
      try {
        await _downloadChannel.invokeMethod<Object?>('enqueue', {
          'url': url,
          'fileName': doc.fileName,
          'title': doc.name,
        });
      } catch (e) {
        debugPrint('Download enqueue failed: $e');
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Could not start the download for ${doc.name}.'),
              backgroundColor: const Color(0xFFC65B46),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
      return;
    }

    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Downloading ${doc.name}…'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 30),
        ),
      );
    try {
      final base = Platform.isAndroid
          ? (await getExternalStorageDirectory() ??
                await getApplicationDocumentsDirectory())
          : await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/M4 Family');
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}/${doc.fileName}');
      await api.dio.download(url, file.path);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Saved ${doc.fileName}'),
            backgroundColor: const Color(0xFF163A2C),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'OPEN',
              textColor: M4Theme.cream,
              onPressed: () =>
                  Share.shareXFiles([XFile(file.path)], subject: doc.name),
            ),
          ),
        );
    } catch (e) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              friendlyApiError(e, fallback: 'Could not download ${doc.name}.'),
            ),
            backgroundColor: const Color(0xFFC65B46),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  } finally {
    _downloading.remove(url);
  }
}

/// A picture document full screen: pinch to zoom, download, close.
class _PictureViewer extends StatelessWidget {
  const _PictureViewer({required this.url, required this.doc});

  final String url;
  final FlatDocument doc;

  @override
  Widget build(BuildContext context) {
    // White status-bar icons over the black page; the phone's bottom bar is
    // left as main.dart sets it.
    return StatusBarIcons(
      background: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          systemOverlayStyle: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(LucideIcons.x),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            doc.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          actions: [
            IconButton(
              tooltip: 'Download',
              icon: const Icon(LucideIcons.download),
              onPressed: () => FlatDocumentActions.download(context, doc),
            ),
          ],
        ),
        body: InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              placeholder: (context, _) => CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation<Color>(
                  M4Theme.loaderGreen(context),
                ),
              ),
              errorWidget: (context, _, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.imageOff,
                    color: Colors.white54,
                    size: 36,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Could not load the picture.',
                    style: GoogleFonts.inter(
                      color: Colors.white70,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
