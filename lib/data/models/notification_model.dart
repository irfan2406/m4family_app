class NotificationModel {
  final String id;
  final String title;
  final String message;
  final String type;
  final bool read;
  final DateTime createdAt;

  /// Website deep-link (e.g. "/support/tickets/:id"). The app ignores this for
  /// routing and uses [metadata] instead, but it is kept for completeness.
  final String? link;

  /// Server-supplied routing hints, e.g. {type: "TICKET_REPLY", ticketId: ...}.
  final Map<String, dynamic> metadata;

  NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.read,
    required this.createdAt,
    this.link,
    this.metadata = const {},
  });

  /// `metadata.type` — e.g. "TICKET_REPLY" when an admin answered a ticket.
  String? get metaType => metadata['type']?.toString();

  /// `metadata.ticketId` — the ticket to open for a TICKET_REPLY notification.
  String? get ticketId => metadata['ticketId']?.toString();

  /// True when this notification is an admin reply on a support ticket.
  bool get isTicketReply =>
      metaType == 'TICKET_REPLY' && (ticketId?.isNotEmpty ?? false);

  /// The admin's answer to a partner's commission request, e.g.
  /// "COMMISSION_APPROVED" or "COMMISSION_DECLINED".
  static bool isCommissionType(String? type) =>
      type?.startsWith('COMMISSION_') ?? false;

  /// The partner's Payment Tracker, at the booking the answer is about.
  /// Server type of "Your referral has booked": a lead this user referred
  /// was closed (sent once per lead, to customers and investors).
  static const referralClosedType = 'REFERRAL_CLOSED';

  /// True for a [referralClosedType] push or list item. The website link
  /// ("/referral/closed" or "/investor/referral/closed") also counts.
  static bool isReferralClosed({String? type, String? link}) {
    if (type == referralClosedType) return true;
    final path = (link ?? '').split('?').first;
    return path == '/referral/closed' || path == '/investor/referral/closed';
  }

  bool get isReferralClosedItem =>
      isReferralClosed(type: metaType, link: link) ||
      isReferralClosed(type: type);

  /// Where tapping a referral-closed message goes: the closed referrals of
  /// the signed-in portal. Null for a partner (CP has no such page).
  static String? referralClosedLocation(String role) {
    final r = role.toLowerCase();
    if (r == 'investor') return '/investor/referral/closed';
    if (r == 'cp') return null;
    return '/profile/referral?filter=closed';
  }

  /// Points the admin gave, or the admin's answer to a redemption request.
  /// Agreed names: POINTS_AWARDED, REDEMPTION_APPROVED, REDEMPTION_REJECTED;
  /// other POINTS_ / REDEMPTION_ / REWARD_ names count too.
  static bool isPointsType(String? type) {
    final t = (type ?? '').toUpperCase();
    return t.startsWith('POINTS_') ||
        t.startsWith('REDEMPTION_') ||
        t.startsWith('REWARD_') ||
        t == 'REFERRAL_REWARDED';
  }

  bool get isPointsItem => isPointsType(metaType) || isPointsType(type);

  /// Where tapping a points or redemption message goes: that portal's POINT
  /// HISTORY. Null for a partner (partners have no reward wallet).
  static String? pointsHistoryLocation(String role) {
    final r = role.toLowerCase();
    if (r == 'investor') return '/investor/referral/points';
    if (r == 'cp') return null;
    return '/profile/referral/points';
  }

  static String commissionLocation(Object? bookingId) {
    final id = bookingId?.toString() ?? '';
    return Uri(
      path: '/cp/visits',
      queryParameters: {'tab': 'payments', if (id.isNotEmpty) 'bookingId': id},
    ).toString();
  }

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metadata'];
    return NotificationModel(
      id: json['_id'] ?? '',
      title: json['title'] ?? '',
      message: json['message'] ?? '',
      type: json['type'] ?? 'Announcement',
      read: json['read'] ?? false,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      link: json['link']?.toString(),
      metadata: rawMeta is Map ? Map<String, dynamic>.from(rawMeta) : const {},
    );
  }

  NotificationModel copyWith({
    String? id,
    String? title,
    String? message,
    String? type,
    bool? read,
    DateTime? createdAt,
    String? link,
    Map<String, dynamic>? metadata,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      title: title ?? this.title,
      message: message ?? this.message,
      type: type ?? this.type,
      read: read ?? this.read,
      createdAt: createdAt ?? this.createdAt,
      link: link ?? this.link,
      metadata: metadata ?? this.metadata,
    );
  }
}
