import 'package:dio/dio.dart';
import 'package:m4_mobile/core/network/api_client.dart';

/// All the signed-in partner's bookings (Payment Tracker and Client Bookings),
/// or null when the answer is not a list of bookings. Throws when the server
/// cannot be reached at all.
///
/// The server answers in pages: [onFirstPage] gets the first one while the
/// rest is on its way. When a later page cannot be had, what [onScreen] holds
/// stays in the list, so a bad connection never takes bookings away.
Future<List<dynamic>?> fetchAllCpBookings(
  ApiClient api, {
  void Function(List<dynamic> bookings)? onFirstPage,
  List<dynamic> Function()? onScreen,
}) async {
  const limit = Duration(seconds: 15);
  final first = _readPage(await api.getCpBookings().timeout(limit));
  if (first == null) return null;
  if (first.pages <= 1) return first.bookings;
  onFirstPage?.call(first.bookings);

  Future<({List<dynamic> bookings, int pages})> load(int page) async {
    final read = _readPage(await api.getCpBookingsPage(page).timeout(limit));
    return read ?? (throw const FormatException('bookings page'));
  }

  // By id: a booking added meanwhile moves another one to the next page,
  // where it would come a second time.
  final all = <Object, dynamic>{};
  void add(Iterable<dynamic> bookings) {
    for (final b in bookings) {
      final id = b is Map ? b['_id'] : null;
      all.putIfAbsent(id?.toString() ?? Object(), () => b);
    }
  }

  try {
    for (var page = 1, pages = 1; page <= pages; page++) {
      // A second try: one hiccup should not cost part of the list.
      final next = await load(page).catchError((_) => load(page));
      final known = all.length;
      add(next.bookings);
      if (all.length == known) break; // nothing new: that was the end
      pages = next.pages;
    }
  } catch (_) {
    add(first.bookings);
    add(onScreen?.call() ?? const []);
  }
  return all.values.toList();
}

({List<dynamic> bookings, int pages})? _readPage(Response res) {
  final body = res.data;
  final data = body is Map && body['status'] == true ? body['data'] : null;
  final raw = data is Map ? data['bookings'] : null;
  if (raw is! List) return null;
  return (
    bookings: List<dynamic>.from(raw),
    pages: int.tryParse('${data['totalPages']}') ?? 1,
  );
}
