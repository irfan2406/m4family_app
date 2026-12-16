/// Where a partner's own list [name] is saved on the phone; null (save and
/// show nothing) when it is not known who is signed in.
///
/// Logging out does not clear these lists, so one key for everybody would show
/// a partner's clients to whoever signs in next on the same phone.
String? partnerCacheKey(String name, Map<String, dynamic>? user) {
  final id = (user?['_id'] ?? user?['id'])?.toString().trim() ?? '';
  return id.isEmpty ? null : '${name}_$id';
}
