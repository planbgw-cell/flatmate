import '../../../../core/network/media_url.dart';
import '../../../location/domain/models/location_item.dart';
import '../../domain/models/feed_extra_meta.dart';
import '../../domain/models/feed_item.dart';

/// App category ↔ FastAPI `feed_type` enum.
const _feedTypeByCategory = {
  FeedCategory.housing: 'REAL_ESTATE',
  FeedCategory.job: 'JOB',
  FeedCategory.community: 'LOCAL_NEWS',
  FeedCategory.market: 'GENERAL',
};

/// `null` for `all` (no server-side filter).
String? feedTypeForCategoryKey(String key) {
  final category = FeedCategoryX.fromKey(key);
  return _feedTypeByCategory[category];
}

FeedCategory categoryForFeedType(String? feedType) {
  for (final entry in _feedTypeByCategory.entries) {
    if (entry.value == feedType) return entry.key;
  }
  return FeedCategory.community;
}

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

final _dongToken = RegExp(r'^[가-힣]+[0-9]*(동|가|읍|면|리)$');
final _parenDong = RegExp(r'\(([가-힣]+[0-9]*(?:동|가|읍|면|리))\)');
final _districtToken = RegExp(r'^[가-힣]+(구|군|시)$');

/// Dong-level label from a road / lot address (collected data often ends
/// with a venue name or lot number):
/// "… 둔산대로 169 (만년동)" → "만년동", "중구 회현동1가 100-115" → "회현동1가",
/// "진안군 진안읍 진무로 1166 …" → "진안읍", "서구 상무누리로 30" → "서구".
String neighborhoodFromAddress(String address) {
  final trimmed = address.trim();
  if (trimmed.isEmpty) return '';
  final paren = _parenDong.firstMatch(trimmed);
  if (paren != null) return paren.group(1)!;
  final tokens = trimmed.split(RegExp(r'\s+'));
  // The 동/읍/면 level follows 구/군/시; later tokens may be venue names
  // ("아트밸리").
  final dong = tokens.firstWhere(_dongToken.hasMatch, orElse: () => '');
  if (dong.isNotEmpty) return dong;
  return tokens.lastWhere(_districtToken.hasMatch, orElse: () => tokens.last);
}

List<String> _stringList(Object? raw) => raw is List
    ? raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
    : const [];

/// `FeedOut` → [FeedItem].
///
/// Structured posts carry typed `extra_meta` (see [ExtraMetaKeys]); posts
/// written before the schema change still hold display keys there
/// (`price_or_condition`, `detail_meta`, `neighborhood`, …).
FeedItem feedItemFromJson(Map<String, dynamic> json) {
  final metaRaw = json['extra_meta'] ?? json['extra'];
  final meta = metaRaw is Map
      ? Map<String, dynamic>.from(metaRaw)
      : const <String, dynamic>{};
  final category = categoryForFeedType(json['feed_type']?.toString());
  final typed = FeedExtraMeta(category, meta);

  var images = _stringList(json['image_urls']);
  if (images.isEmpty) images = _stringList(meta['image_urls']);
  images = images.map(resolveMediaUrl).toList();
  final thumbnail = resolveMediaUrl(
    json['thumbnail_url']?.toString() ??
        (images.isNotEmpty ? images.first : meta['thumbnail_url']?.toString()),
  );

  final legacyBadges = <FeedBadge>[
    for (final b in (meta['badges'] as List?) ?? const [])
      ...FeedBadge.values.where((e) => e.name == b.toString()),
  ];
  final legacyDetail = <String, String>{};
  final legacyDetailRaw = meta['detail_meta'];
  if (legacyDetailRaw is Map) {
    legacyDetailRaw.forEach((key, value) {
      legacyDetail[key.toString()] = value.toString();
    });
  }

  final address = json['address']?.toString() ?? '';
  final neighborhood =
      meta['neighborhood']?.toString() ?? neighborhoodFromAddress(address);

  final postedAt = DateTime.tryParse(json['published_at']?.toString() ?? '') ??
      DateTime.tryParse(json['created_at']?.toString() ?? '') ??
      DateTime.now();

  final landing = _nonEmpty(json['landing_url']) ?? _nonEmpty(meta['landing_url']);
  final isPromotion = json['source'] == 'PROMOTION' ||
      (int.tryParse('${json['id']}') ?? 0) < 0 ||
      meta['is_promotion'] == true;
  final nickname = _nonEmpty(json['author_nickname']) ??
      _nonEmpty(meta['author_nickname']);
  // Promotions show the business (FeedOut carries it as `source_name`), not
  // the linked advertiser account.
  final authorName = isPromotion
      ? _nonEmpty(json['business_name']) ??
          _nonEmpty(meta['business_name']) ??
          _nonEmpty(json['source_name']) ??
          nickname
      : nickname ?? _nonEmpty(json['source_name']);

  return FeedItem(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    neighborhood: neighborhood,
    postedAt: postedAt.toLocal(),
    // Server-formatted text first ("15,000원", "월세 500/45", "나눔").
    priceOrCondition: _nonEmpty(json['price_text']) ??
        (typed.isStructured
            ? typed.priceLabel
            : meta['price_or_condition']?.toString() ?? ''),
    thumbnailUrl: thumbnail,
    imageUrls: images,
    likeCount: (json['like_count'] as num?)?.toInt() ??
        (meta['like_count'] as num?)?.toInt() ??
        0,
    isFavorite: json['is_liked'] as bool? ?? false,
    tradeStatus: TradeStatus.fromCode(json['trade_status']),
    latitude: (json['lat'] as num?)?.toDouble(),
    longitude: (json['lng'] as num?)?.toDouble(),
    isPublicData: json['is_public_data'] == true,
    sourceName: _nonEmpty(json['source_name']),
    address: _nonEmpty(json['address']),
    chatCount: (meta['chat_count'] as num?)?.toInt() ?? 0,
    category: category,
    badges: typed.isStructured ? typed.badges : legacyBadges,
    isBumped: meta['is_bumped'] as bool? ?? false,
    description: _nonEmpty(json['content']) == null
        ? json['summary']?.toString() ?? ''
        : json['content'].toString(),
    // Collected (external) feeds have no author → "이웃".
    authorName: authorName ?? '이웃',
    authorAvatarUrl: _nonEmpty(
      resolveMediaUrl(json['author_profile_image']?.toString()),
    ),
    // Promotions carry the advertiser as `author_user_id` instead.
    authorId: _nonEmpty(json['author_id']) ??
        _nonEmpty(json['author_user_id']) ??
        _nonEmpty(meta['author_user_id']),
    ctaLabel: meta['cta_label']?.toString() ??
        (category == FeedCategory.job ? '지원하기' : '채팅하기'),
    detailMeta: typed.isStructured
        ? {for (final row in typed.rows) row.label: row.value}
        : legacyDetail,
    extraMeta: meta,
    source: _nonEmpty(json['source']),
    landingUrl: landing == null ? null : resolveMediaUrl(landing),
  );
}

/// `PromotionPublicOut` (`GET /promotions/{id}`) → [FeedItem] with the same
/// negative id the feed list uses (`-{promotion id}`).
FeedItem feedItemFromPromotionJson(Map<String, dynamic> json) {
  final promotionId = (json['id'] as num?)?.toInt() ?? 0;
  final summary = json['summary']?.toString() ?? '';
  final body = json['detail_body']?.toString() ?? '';
  return feedItemFromJson({
    'id': -promotionId,
    'source': 'PROMOTION',
    'feed_type': 'GENERAL',
    'title': json['title'],
    'content': [summary, body].where((s) => s.trim().isNotEmpty).join('\n\n'),
    'author_nickname': json['business_name'],
    'source_name': json['business_name'],
    'address': json['address'],
    'lat': json['lat'],
    'lng': json['lng'],
    'thumbnail_url': json['thumbnail_url'],
    'image_urls': json['gallery_urls'],
    'author_user_id': json['author_user_id'],
    'landing_url': json['landing_url'],
    'extra_meta': {
      'is_promotion': true,
      'promotion_id': promotionId,
      'badge_label': ?json['badge_label'],
      'benefit_text': ?json['benefit_text'],
      'target_url': ?json['target_url'],
      'has_chat_owner': json['has_chat_owner'] == true,
    },
  });
}

/// `FeedUpdate` body for `PATCH /feeds/{id}` (all editable fields).
Map<String, dynamic> feedUpdateToJson({
  required String title,
  required String content,
  required Map<String, dynamic> extraMeta,
  required List<String> imageUrls,
}) {
  return {
    'title': title,
    'content': content,
    'extra_meta': extraMeta,
    'image_urls': imageUrls,
  };
}

/// [FeedItem] → `FeedCreate` body for `POST /feeds`.
///
/// [FeedItem.imageUrls] must hold the URLs returned by `POST /uploads/images`;
/// `extra_meta` only accepts the per-type keys (no display helpers).
Map<String, dynamic> feedCreateToJson(FeedItem item, {LocationItem? location}) {
  return {
    'feed_type': _feedTypeByCategory[item.category] ?? 'GENERAL',
    'title': item.title,
    'content': item.description,
    // Server dong (`[우리 동네]` lists filter by it); mock ids are skipped.
    'location_id': ?int.tryParse(location?.id ?? ''),
    if (location != null) 'lat': location.latitude,
    if (location != null) 'lng': location.longitude,
    if (location != null) 'address': location.fullName,
    'image_urls': item.imageUrls,
    'extra_meta': item.extraMeta,
  };
}
