import 'package:m4_mobile/core/network/api_client.dart';

/// The project ids in an answer from GET or POST /api/user/favorites. `data`
/// is a list of ids; a list of projects is read by their `_id`. Null when
/// the answer says no or carries no list.
Set<String>? favoriteIdsFrom(Object? body) {
  if (body is! Map || body['status'] == false) return null;
  final data = body['data'];
  if (data is! List) return null;
  final ids = <String>{};
  for (final item in data) {
    final id = item is Map ? (item['_id'] ?? item['id']) : item;
    final text = id?.toString().trim() ?? '';
    if (text.isNotEmpty) ids.add(text);
  }
  return ids;
}

/// The first real project id (24 hex characters) among [candidates]: the
/// favourites are kept by id, and a route slug ("cledor") is not one.
String? favoriteProjectId(Iterable<Object?> candidates) {
  final objectId = RegExp(r'^[0-9a-fA-F]{24}$');
  for (final candidate in candidates) {
    final text = candidate?.toString().trim() ?? '';
    if (objectId.hasMatch(text)) return text;
  }
  return null;
}

/// The heart on a property page, kept on the server as the website does:
/// GET /api/user/favorites when the page opens, and on a tap (shown at once)
/// POST /api/user/favorites `{projectId}`, which adds or removes it and
/// answers with the new list. A refused or failed tap goes back.
class FavoriteHeart {
  String? _loadedFor;
  int _taps = 0;

  /// Whether [projectId] is a favourite, read once per id. Null when there is
  /// no id, it was read already, the server could not say, or a tap came
  /// after the read started (the tap's answer decides then).
  Future<bool?> load(ApiClient api, String? projectId) async {
    if (projectId == null || projectId == _loadedFor) return null;
    _loadedFor = projectId;
    final taps = _taps;
    Set<String>? ids;
    try {
      ids = favoriteIdsFrom((await api.getFavorites()).data);
    } catch (_) {}
    // A failed read may be tried again (once the page knows the real id).
    if (ids == null) _loadedFor = null;
    if (taps != _taps) return null;
    return ids?.contains(projectId);
  }

  /// Sends a tap that made the heart [wanted]. Returns the state to show: the
  /// server's list when it sends one, the old state when the tap failed. Null
  /// when there is no id or a later tap replaced this one.
  Future<bool?> tap(ApiClient api, String? projectId, bool wanted) async {
    if (projectId == null) return null;
    final mine = ++_taps;
    bool real;
    try {
      final body = (await api.toggleFavorite(projectId)).data;
      final ids = favoriteIdsFrom(body);
      if (ids != null) {
        real = ids.contains(projectId);
      } else {
        real = body is Map && body['status'] == false ? !wanted : wanted;
      }
    } catch (_) {
      real = !wanted;
    }
    return mine == _taps ? real : null;
  }
}
