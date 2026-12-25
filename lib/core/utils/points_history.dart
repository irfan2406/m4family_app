/// A person's points history, for the customer and investor Referral pages
/// and the full POINT HISTORY page behind their SEE ALL button.
///
/// It is made from two server lists:
/// * transactions: points earned and used (`/api/rewards/transactions`, or
///   the customer dashboard's `transactions`). `type` DEBIT = points used.
/// * redemptions: rewards the person asked for (`/api/rewards/redemptions`),
///   with the reward, the points, the status (pending until the admin
///   answers) and the admin's remarks.
///
/// A redemption's own points line is folded into the redemption, so one
/// redeemed reward reads as one line: its name, the points and the admin's
/// answer.
library;

/// How a status reads: waiting, done, refused, or no answer needed.
enum PointsTone { neutral, pending, approved, rejected }

class PointsEntry {
  const PointsEntry({
    required this.title,
    required this.points,
    required this.isDebit,
    this.note = '',
    this.date,
    this.status = '',
    this.tone = PointsTone.neutral,
    this.isRedemption = false,
  });

  /// "TYPE - detail" as the website writes it, e.g. "DEBIT - GIFT VOUCHER"
  /// or "REDEMPTION - GIFT VOUCHER".
  final String title;

  /// A second line when there is more to say: the reason the server gave,
  /// or the admin's remarks on a redemption. Empty for none.
  final String note;

  /// Always zero or more; [isDebit] gives the sign.
  final num points;

  /// Points used (shown with a minus).
  final bool isDebit;
  final DateTime? date;

  /// As the server sent it (empty when it sent none).
  final String status;
  final PointsTone tone;

  /// A reward the person asked for (from the redemptions list).
  final bool isRedemption;
}

class PointsHistory {
  PointsHistory._();

  /// Lines shown on the Referral page; the rest are behind SEE ALL.
  static const previewCount = 5;

  /// The list inside a `{status, data}` answer (or a bare list).
  static List<dynamic> listFrom(dynamic body) {
    final data = body is Map ? body['data'] : body;
    if (data is List) return data;
    if (data is Map) {
      for (final k in const [
        'items',
        'transactions',
        'redemptions',
        'history',
        'rows',
      ]) {
        final v = data[k];
        if (v is List) return v;
      }
    }
    return const [];
  }

  /// `availablePoints` from GET /api/rewards/wallet: the points that can be
  /// redeemed. Backend, 24 Dec 2026: the user's separate `loyaltyPoints`
  /// number (what the admin's points edit changes) cannot be, so it is never
  /// shown as the balance. Null when the answer carries no such figure.
  static num? availablePointsFrom(dynamic body) {
    if (body is! Map || body['status'] == false) return null;
    final data = body['data'];
    final n = data is Map ? _num(data['availablePoints']) : null;
    // Shown as a whole number (1200, not 1200.0).
    return n == null || n != n.roundToDouble() ? n : n.toInt();
  }

  /// Backend: a refused redemption's points go back to the wallet.
  static const pointsReturnedNote = 'Points returned to your wallet.';

  static const _debitTypes = {
    'DEBIT',
    'REDEMPTION',
    'REDEEM',
    'REDEEMED',
    'WITHDRAWAL',
  };

  static final _objectId = RegExp(r'^[0-9a-fA-F]{24}$');

  /// A redemption's points line and the redemption itself are made at the
  /// same moment; this is how far apart they may be when the line does not
  /// name the redemption.
  static const _sameMoment = Duration(minutes: 5);

  static String _text(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s == 'null' ? '' : s;
  }

  static num? _num(dynamic v) {
    if (v == null) return null;
    if (v is num) return v;
    return num.tryParse(v.toString().replaceAll(RegExp(r'[^0-9.\-]'), ''));
  }

  static DateTime? _date(dynamic v) => DateTime.tryParse(_text(v))?.toLocal();

  /// The points on a transaction. Not every line keeps them under `amount`
  /// (referral credits use `pointsEarned`), so the first key with a non-zero
  /// value wins. May be negative.
  static num amountOf(Map txn) {
    const keys = [
      'amount',
      'points',
      'pointsEarned',
      'pointsAwarded',
      'pointsCredited',
      'value',
      'credit',
    ];
    for (final k in keys) {
      final n = _num(txn[k]);
      if (n != null && n != 0) return n;
    }
    return 0;
  }

  /// Points used: type DEBIT (the website's rule) or a redemption type, or
  /// a negative amount.
  static bool isDebit(Map txn) =>
      _debitTypes.contains(_text(txn['type']).toUpperCase()) ||
      amountOf(txn) < 0;

  /// Pending, approved or rejected, from the words the server uses.
  static PointsTone toneOf(String status) {
    final s = status.toLowerCase();
    if (s.isEmpty) return PointsTone.neutral;
    if (RegExp(r'reject|declin|cancel|fail|denied').hasMatch(s)) {
      return PointsTone.rejected;
    }
    if (RegExp(r'pend|request|process|review|wait|hold').hasMatch(s)) {
      return PointsTone.pending;
    }
    if (RegExp(
      r'approv|complet|fulfil|deliver|success|done|redeemed|issued|paid|credited|settled',
    ).hasMatch(s)) {
      return PointsTone.approved;
    }
    return PointsTone.neutral;
  }

  static Map? _reward(Map redemption) {
    for (final k in const ['rewardId', 'reward']) {
      final v = redemption[k];
      if (v is Map) return v;
    }
    return null;
  }

  /// The reward's name on a redemption.
  static String rewardTitle(Map redemption) {
    final reward = _reward(redemption);
    for (final v in [
      reward?['title'],
      reward?['name'],
      redemption['rewardTitle'],
      redemption['title'],
    ]) {
      final s = _text(v);
      if (s.isNotEmpty) return s;
    }
    return 'Reward';
  }

  static num _redemptionPoints(Map redemption) {
    for (final v in [
      redemption['pointsUsed'],
      redemption['points'],
      _reward(redemption)?['requiredPoints'],
    ]) {
      final n = _num(v);
      if (n != null && n != 0) return n.abs();
    }
    return 0;
  }

  /// Every line, newest first.
  static List<PointsEntry> build({
    required List<dynamic> transactions,
    List<dynamic> redemptions = const [],
  }) {
    final reds = redemptions.whereType<Map>().toList();
    final byId = <String, int>{};
    for (var i = 0; i < reds.length; i++) {
      final id = _text(reds[i]['_id'] ?? reds[i]['id']);
      if (id.isNotEmpty) byId[id] = i;
    }
    final paired = <int>{};
    final entries = <PointsEntry>[];

    for (final raw in transactions) {
      if (raw is! Map) continue;
      final debit = isDebit(raw);
      final amount = amountOf(raw).abs();

      // The redemption this line is about, when it names one.
      int? linked;
      for (final k in const ['referenceId', 'reference', 'redemptionId']) {
        final i = byId[_text(raw[k])];
        if (i != null) {
          linked = i;
          break;
        }
      }
      // Points taken for a redemption: the redemption's line stands for it.
      if (debit) {
        final own = linked != null && !paired.contains(linked)
            ? linked
            : (linked == null
                  ? _sameMomentMatch(raw, amount, reds, paired)
                  : null);
        if (own != null) {
          paired.add(own);
          continue;
        }
      }
      // Anything else about a redemption (e.g. points given back after a
      // refusal) names the reward.
      entries.add(
        _fromTransaction(
          raw,
          debit,
          amount,
          linked == null ? '' : rewardTitle(reds[linked]),
        ),
      );
    }
    for (final r in reds) {
      entries.add(_fromRedemption(r));
    }

    // Newest first; lines without a date keep their order at the end.
    final indexed = entries.asMap().entries.toList()
      ..sort((a, b) {
        final da = a.value.date;
        final db = b.value.date;
        if (da == null && db == null) return a.key.compareTo(b.key);
        if (da == null) return 1;
        if (db == null) return -1;
        final c = db.compareTo(da);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  /// An unpaired redemption for the same points made at about the same time
  /// as this points-used line (the closest one), or null.
  static int? _sameMomentMatch(
    Map txn,
    num amount,
    List<Map> reds,
    Set<int> paired,
  ) {
    final when = _date(txn['createdAt']);
    if (when == null || amount == 0) return null;
    int? best;
    Duration? bestGap;
    for (var i = 0; i < reds.length; i++) {
      if (paired.contains(i)) continue;
      if (_redemptionPoints(reds[i]) != amount) continue;
      final at = _date(reds[i]['createdAt']);
      if (at == null) continue;
      final gap = at.difference(when).abs();
      if (gap > _sameMoment) continue;
      if (bestGap == null || gap < bestGap) {
        best = i;
        bestGap = gap;
      }
    }
    return best;
  }

  static PointsEntry _fromTransaction(
    Map t,
    bool debit,
    num amount,
    String rewardName,
  ) {
    final type = _text(t['type']).toUpperCase();
    final kind = type.isNotEmpty ? type : (debit ? 'DEBIT' : 'CREDIT');
    var reference = _text(t['reference']);
    // A bare database id tells the person nothing.
    if (_objectId.hasMatch(reference)) reference = '';
    final reason = _text(t['reason']);
    final detail = rewardName.isNotEmpty
        ? rewardName
        : (reference.isNotEmpty ? reference : reason);
    final status = _text(t['status']);
    return PointsEntry(
      title: (detail.isEmpty ? kind : '$kind - $detail').toUpperCase(),
      note: reason.isNotEmpty && reason != detail ? reason : '',
      points: amount,
      isDebit: debit,
      date: _date(t['createdAt']),
      status: status,
      tone: toneOf(status),
    );
  }

  static PointsEntry _fromRedemption(Map r) {
    final status = _text(r['status']);
    final tone = toneOf(status);
    final remarks = _text(r['adminRemarks'] ?? r['remarks']);
    return PointsEntry(
      title: 'REDEMPTION - ${rewardTitle(r)}'.toUpperCase(),
      // A refusal says the points came back, after the admin's reason.
      note: tone != PointsTone.rejected
          ? remarks
          : (remarks.isEmpty
                ? pointsReturnedNote
                : '$remarks · $pointsReturnedNote'),
      points: _redemptionPoints(r),
      isDebit: true,
      date: _date(r['createdAt']),
      status: status,
      tone: tone,
      isRedemption: true,
    );
  }
}
