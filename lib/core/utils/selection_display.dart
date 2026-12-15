/// Shared rendering helper for custom-view / interior "selections".
///
/// The backend `selections` object comes in two shapes:
///   * Nested by room:  { "Living Room": { "<categoryId>": { name: ... }, ... }, ... }
///   * Flat by category: { "<categoryId>": { name: ... }, ... }
/// plus bookkeeping keys ("space", "spaces", "status") which must be skipped.
///
/// Category ids are resolved to human names via [categoryNames] — the top-level
/// `categoryNames: { "<categoryId>": "Flooring", ... }` returned by
/// GET /api/custom-views/my. When a category id cannot be resolved the raw id
/// is shown (same as the old behaviour), so nothing is ever lost.
///
/// Used by both the "My Custom Views" history and the Selection Logs screens so
/// they render identically: "Room → Category: Material", grouped by room.
class SelectionRow {
  /// Room / space label. Empty when the selection is flat (no room grouping).
  final String room;

  /// Resolved category name, e.g. "Flooring".
  final String category;

  /// Chosen option / material, e.g. "Italian Marble".
  final String material;

  /// [material] with its code, e.g. "Tiles · 003" — names are not unique.
  final String materialWithCode;

  const SelectionRow({
    required this.room,
    required this.category,
    required this.material,
    required this.materialWithCode,
  });

  /// "Room → Category", or just "Category" when there is no room.
  String get label =>
      room.trim().isEmpty ? category : '${room.trim()} → $category';
}

/// Flattens a `selections` map into display rows, grouped by room (insertion
/// order is preserved, so each room's categories stay contiguous).
List<SelectionRow> buildSelectionRows(Map? selections, Map? categoryNames) {
  final rows = <SelectionRow>[];
  if (selections == null) return rows;

  String resolveCategory(String id) {
    final name = categoryNames?[id];
    if (name != null && name.toString().trim().isNotEmpty) {
      return name.toString();
    }
    return id;
  }

  String? materialOf(dynamic opt) {
    if (opt is Map) {
      final m = opt['name'] ?? opt['title'] ?? opt['label'];
      return m?.toString();
    }
    if (opt == null) return null;
    final s = opt.toString().trim();
    return s.isEmpty ? null : s;
  }

  selections.forEach((key, val) {
    final k = key.toString();
    if (k == 'space' || k == 'spaces' || k == 'status') return;

    // A per-room map is a Map whose top level is NOT itself an option
    // (no name/_id/title/label) — its entries are { categoryId: option }.
    final bool isNestedRoom =
        val is Map &&
        val['name'] == null &&
        val['_id'] == null &&
        val['title'] == null &&
        val['label'] == null;

    if (isNestedRoom) {
      val.forEach((catId, opt) {
        final material = materialOf(opt);
        if (material != null) {
          rows.add(
            SelectionRow(
              room: k,
              category: resolveCategory(catId.toString()),
              material: material,
              materialWithCode: withMaterialCode(material, opt),
            ),
          );
        }
      });
    } else {
      // Flat: the key is the category id, val is the option.
      final material = materialOf(val);
      if (material != null) {
        rows.add(
          SelectionRow(
            room: '',
            category: resolveCategory(k),
            material: material,
            materialWithCode: withMaterialCode(material, val),
          ),
        );
      }
    }
  });

  return rows;
}

/// [name] followed by the option's material code: "Tiles · 003". Just [name]
/// when there is no code, or when the admin already wrote it into the name.
String withMaterialCode(String name, dynamic option) {
  final code = option is Map
      ? (option['materialCode'] ?? '').toString().trim()
      : '';
  final label = name.trim();
  final inName = RegExp(
    '(^|[^a-z0-9])${RegExp.escape(code)}(\$|[^a-z0-9])',
    caseSensitive: false,
  ).hasMatch(label);
  if (code.isEmpty || inName) {
    return label;
  }
  return label.isEmpty ? code : '$label · $code';
}

/// True when [saved] (the chosen option) is the catalogue option [option].
///
/// Compared by `_id`, as on the web: the admin may give every material in a
/// category the same name (four tiles all called "Tiles"), so a name match
/// ticks all of them. A record saved without an id is matched on everything
/// that tells two materials apart.
bool isSameSelectionOption(dynamic saved, dynamic option) {
  if (saved is! Map || option is! Map) return false;
  String text(dynamic v) => (v ?? '').toString().trim();

  final savedId = text(saved['_id']);
  final optionId = text(option['_id']);
  if (savedId.isNotEmpty && optionId.isNotEmpty) return savedId == optionId;

  return text(option['name']).isNotEmpty &&
      [
        'name',
        'materialCode',
        'image',
        'colorCode',
      ].every((k) => text(saved[k]) == text(option[k]));
}
