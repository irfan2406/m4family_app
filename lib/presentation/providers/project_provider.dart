import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show compute;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

// The guest home persists the last successful catalog payload to this file. The
// projects provider reuses its `projects` slice as a fallback so the Properties
// screen still shows data when the backend is slow or returns a 504 (the
// projects endpoint is bloated by a multi-MB base64 hero image and times out).
File get _homeCacheFile =>
    File('${Directory.systemTemp.path}/m4_guest_home_cache.json');

Future<List<dynamic>?> _loadCachedProjects() async {
  try {
    final f = _homeCacheFile;
    if (!await f.exists()) return null;
    // Multi-MB payload: decode on a background isolate so the first
    // frames are not blocked by parsing base64-laden JSON.
    final map = await compute(jsonDecode, await f.readAsString());
    final list = map is Map ? map['projects'] : null;
    return (list is List && list.isNotEmpty) ? list : null;
  } catch (_) {
    return null;
  }
}

/// Persists a freshly fetched catalog into the shared home cache.
///
/// Without this the live payload was thrown away whenever the grace window
/// below won the race (which it always does — the endpoint takes ~90s), so the
/// app kept falling back to an empty catalog forever. Saving the live payload
/// lets the app heal itself: the next read gets real projects with real
/// ObjectIds (needed for bookings/visits, which require a real `_id`).
Future<void> _saveCachedProjects(List<dynamic> projects) async {
  try {
    final f = _homeCacheFile;
    Map<String, dynamic> map = {};
    if (await f.exists()) {
      final decoded = await compute(jsonDecode, await f.readAsString());
      if (decoded is Map) map = Map<String, dynamic>.from(decoded);
    }
    // Merge — the guest home owns the communities/media slices of this file.
    map['projects'] = projects;
    await f.writeAsString(await compute(jsonEncode, map));
  } catch (_) {
    // Best-effort cache; never surface to the UI.
  }
}

/// The one live catalog fetch of this app session, shared by every run of
/// [projectsProvider].
///
/// The payload is ~9 MB and takes ~100s, so it must be downloaded once and
/// once only: without this memo the `invalidateSelf` below (which fires as soon
/// as the real catalog is ready to replace the fallback) would start a second
/// identical download. Cleared again when a fetch fails, so the RETRY button
/// and the AsyncError recovery in the home screens still re-issue it.
Future<List<dynamic>>? _liveCatalog;

/// When [_liveCatalog] finished. Null while the request is still in flight.
DateTime? _liveCatalogAt;

/// How long a COMPLETED catalog fetch keeps being reused before the next read
/// goes back to the network.
///
/// The memo used to have no expiry at all: the first successful fetch was held
/// in [_liveCatalog] for the rest of the app session and only ever cleared on
/// error. Every later `ref.invalidate(projectsProvider)` — the home screens'
/// refresh, the RETRY buttons — re-ran this provider but was handed that same
/// finished future straight back, so the network was never touched again and a
/// project edited on the backend (a new hero image, say) could not appear until
/// the app was killed and reopened.
///
/// A window rather than no memo at all: an in-flight request is still shared by
/// every caller (see below), and the `invalidateSelf` re-read a few lines down
/// still resolves instantly instead of downloading the multi-MB payload twice.
const Duration _catalogFreshFor = Duration(seconds: 20);

/// Forgets the memoised catalog so the next read of [projectsProvider] goes
/// back to the network. Live sync calls this when the server reports that the
/// catalog changed, so the refresh can't be served the pre-change copy.
void forgetCatalogMemo() {
  _liveCatalog = null;
  _liveCatalogAt = null;
}

final projectsProvider = FutureProvider<List<dynamic>>((ref) async {
  final apiClient = ref.watch(apiClientProvider);

  // Live fetch with cold-start timeout retries. Throws on final failure.
  Future<List<dynamic>> fetchLive() async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final response = await apiClient.getProjects();
        if (response.statusCode == 200 || response.statusCode == 201) {
          return (response.data['data'] ?? []) as List<dynamic>;
        }
        throw Exception('Failed to load projects (${response.statusCode})');
      } on DioException catch (e) {
        lastError = e;
        final retryable =
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.connectionError;
        // Stop after the last attempt, or immediately on a non-timeout error
        // (e.g. a 504) — retrying a 60s gateway timeout just makes users wait.
        if (!retryable || attempt == 2) break;
        await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
      } catch (e) {
        lastError = e;
        break;
      }
    }
    throw lastError ?? Exception('Failed to load projects');
  }

  // Start that fetch at most once per session, and persist each success right
  // here so the 9 MB cache is written once rather than on every provider run.
  Future<List<dynamic>> liveOnce() {
    final pending = _liveCatalog;
    final finishedAt = _liveCatalogAt;
    // Still in flight (finishedAt == null): share it, so the screens that all
    // read this on startup cause ONE download. Finished: reuse it only while
    // it is still fresh, then fetch again so backend edits show up.
    if (pending != null &&
        (finishedAt == null ||
            DateTime.now().difference(finishedAt) < _catalogFreshFor)) {
      return pending;
    }
    final started = fetchLive().then((data) async {
      if (data.isNotEmpty) await _saveCachedProjects(data);
      return data;
    });
    _liveCatalog = started;
    _liveCatalogAt = null;
    // Stamp a success so it ages out, and forget a failure so the next read
    // hits the network again. Uses then(onError:) rather than catchError so the
    // derived future completes normally and never reports an unhandled async
    // error.
    unawaited(
      started.then(
        (_) {
          if (identical(_liveCatalog, started)) {
            _liveCatalogAt = DateTime.now();
          }
        },
        onError: (Object _) {
          if (identical(_liveCatalog, started)) {
            _liveCatalog = null;
            _liveCatalogAt = null;
          }
        },
      ),
    );
    return started;
  }

  // Fallback shown while / instead of the live data: the last cached payload,
  // else an empty catalog. Backend-driven — we never fabricate stock projects;
  // the screens show their own empty/error state instead.
  final cached = await _loadCachedProjects();
  final fallback = cached ?? <dynamic>[];

  var disposed = false;
  ref.onDispose(() => disposed = true);

  // Stale-while-revalidate: race the live fetch against a short grace window.
  // If it wins with fresh data, use it; if the backend is slow (the projects
  // payload is bloated by a multi-MB base64 hero), return the fallback at ~8s
  // instead of blocking the screen for the full ~100s.
  final live = liveOnce()
      .then<List<dynamic>?>((v) => v)
      .catchError((_) => null);

  final result = await Future.any<List<dynamic>?>([
    live,
    Future<List<dynamic>?>.delayed(const Duration(seconds: 8), () => null),
  ]);

  // Served the fallback because the grace window won? Then re-read this
  // provider the moment the real catalog arrives, so the list replaces the
  // placeholders — or a stale cache — on its own instead of showing the wrong
  // properties until the app is restarted. This used to be guarded on "the
  // cache was empty", which left a cache of placeholders (the guest home can
  // persist one) stuck on screen for good. The re-read resolves instantly
  // from the memo above and takes the `result != null` branch, so it happens
  // exactly once: no loop, and no second download.
  if (result == null) {
    unawaited(
      live.then((data) {
        if (data == null || data.isEmpty || disposed) return;
        ref.invalidateSelf();
      }),
    );
  }

  return result ?? fallback;
});

// Helper Providers for unique filter values
final projectLocationsProvider = Provider<List<String>>((ref) {
  final projects = ref.watch(projectsProvider).value ?? [];
  final locations = projects
      .map((p) => p['location']?['name']?.toString() ?? '')
      .where((name) => name.isNotEmpty)
      .toSet()
      .toList();
  locations.sort();
  return locations;
});

final projectCategoriesProvider = Provider<List<String>>((ref) {
  final projects = ref.watch(projectsProvider).value ?? [];
  final categories = projects
      .map((p) => p['category']?['name']?.toString() ?? '')
      .where((name) => name.isNotEmpty)
      .toSet()
      .toList();
  categories.sort();
  return categories;
});

// Filter State Providers
final projectFilterProvider = StateProvider<String>((ref) => 'Ongoing');
final selectedLocationsProvider = StateProvider<List<String>>((ref) => []);
final selectedBudgetsProvider = StateProvider<List<String>>((ref) => []);
final selectedTypesProvider = StateProvider<List<String>>((ref) => []);
final selectedConfigsProvider = StateProvider<List<String>>((ref) => []);
final selectedAreasProvider = StateProvider<List<String>>((ref) => []);

// Layout provider: true = Grid (Large Cards), false = List (Compact Rows)
final projectLayoutProvider = StateProvider<bool>((ref) => true);

final filteredProjectsProvider = Provider<List<dynamic>>((ref) {
  final projectsAsync = ref.watch(projectsProvider);
  final statusFilter = ref.watch(projectFilterProvider);
  final selectedLocs = ref.watch(selectedLocationsProvider);
  final selectedBudgets = ref.watch(selectedBudgetsProvider);
  final selectedTypes = ref.watch(selectedTypesProvider);
  final selectedConfigs = ref.watch(selectedConfigsProvider);
  final selectedAreas = ref.watch(selectedAreasProvider);

  return projectsAsync.when(
    data: (projects) {
      final filtered = projects.where((p) {
        // 1. Status Filter (Ongoing/Upcoming/Completed)
        final status = p['status']?.toString().toLowerCase() ?? '';
        final matchesStatus =
            statusFilter == 'All' || status == statusFilter.toLowerCase();

        // 2. Location Filter (Case-insensitive)
        final projectLoc =
            p['location']?['name']?.toString().toUpperCase() ?? '';
        final matchesLoc =
            selectedLocs.isEmpty ||
            selectedLocs.any(
              (loc) =>
                  projectLoc == loc.toUpperCase() ||
                  projectLoc.contains(loc.toUpperCase()),
            );

        // 3. Configuration Filter (e.g. "2 BHK") - searches in title, description and config fields if any
        bool matchesConfig = selectedConfigs.isEmpty;
        if (!matchesConfig) {
          final title = p['title']?.toString().toUpperCase() ?? '';
          final desc = p['description']?.toString().toUpperCase() ?? '';
          matchesConfig = selectedConfigs.any(
            (c) =>
                title.contains(c.toUpperCase()) ||
                desc.contains(c.toUpperCase()),
          );
        }

        // 4. Area Filter (e.g. "< 1000") - searches in description
        bool matchesArea = selectedAreas.isEmpty;
        if (!matchesArea) {
          final desc = p['description']?.toString().toUpperCase() ?? '';
          // Handle simple numeric matching or range matching
          matchesArea = selectedAreas.any((a) {
            final firstWord = a.split(' ')[0].toUpperCase();
            return desc.contains(firstWord) || desc.contains(a.toUpperCase());
          });
        }

        // 5. Legacy Filters (Budget/Type)
        final matchesType =
            selectedTypes.isEmpty ||
            selectedTypes.any(
              (t) =>
                  p['category']?['name']?.toString().toUpperCase() ==
                  t.toUpperCase(),
            );
        bool matchesBudget = selectedBudgets.isEmpty;
        if (!matchesBudget) {
          // Prefer the backend's numeric `priceValue` (in rupees); it is
          // reliable regardless of how `startingPrice` is formatted. Fall back
          // to parsing `startingPrice` (assumed in Cr) only when `priceValue`
          // is absent/null, preserving behaviour for not-yet-populated data.
          final pvRaw = p['priceValue'];
          final num? priceRupees = pvRaw is num
              ? pvRaw
              : (pvRaw is String ? num.tryParse(pvRaw.trim()) : null);
          final double priceCr = priceRupees != null
              ? priceRupees / 10000000.0 // rupees -> crore (1 Cr = 1e7)
              : (double.tryParse(
                      (p['startingPrice']?.toString() ?? '')
                          .replaceAll(RegExp(r'[^\d.]'), ''),
                    ) ??
                    0);
          matchesBudget = selectedBudgets.any((b) {
            switch (b) {
              case '< 5 Cr':
                return priceCr < 5;
              case '5 - 10 Cr':
                return priceCr >= 5 && priceCr <= 10;
              case '10 - 20 Cr':
                return priceCr >= 10 && priceCr <= 20;
              case '20 Cr +':
                return priceCr > 20;
              default:
                return true;
            }
          });
        }

        return matchesStatus &&
            matchesLoc &&
            matchesType &&
            matchesBudget &&
            matchesConfig &&
            matchesArea;
      }).toList();

      // Web parity: newest first. The catalog already returns createdAt
      // DESCENDING (Skyline Heights → Cledor → skai → Clédor → Ocean View →
      // M4 Aura Heights) and the web CP list renders exactly that order, so a
      // newly added project lands at the top. This used to sort ASCENDING to
      // match an older web build; the live web now shows the reverse, which
      // is why the app listed CLÉDOR first where the web starts at SKYLINE
      // HEIGHTS. Sort explicitly rather than trusting arrival order, keyed on
      // createdAt (falling back to the Mongo _id, which encodes create time).
      filtered.sort((a, b) {
        final ka = (a['createdAt'] ?? a['_id'] ?? '').toString();
        final kb = (b['createdAt'] ?? b['_id'] ?? '').toString();
        return kb.compareTo(ka);
      });
      return filtered;
    },
    loading: () => [],
    error: (e, s) => [],
  );
});
