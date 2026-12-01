/// `ReportCreate.reason` values accepted by `POST /reports/feeds`.
///
/// UI exposes five chips; [abuse] is sent as `INAPPROPRIATE` for server
/// compatibility (see [ReportReason.apiCode]).
enum ReportReason {
  spam('SPAM', '스팸·홍보'),
  abuse('ABUSE', '욕설·비방'),
  fraud('FRAUD', '사기 의심'),
  inappropriate('INAPPROPRIATE', '부적절한 콘텐츠'),
  other('OTHER', '기타');

  const ReportReason(this.code, this.label);
  final String code;
  final String label;

  /// Wire value for the API (ABUSE → INAPPROPRIATE).
  String get apiCode => this == ReportReason.abuse ? 'INAPPROPRIATE' : code;
}
