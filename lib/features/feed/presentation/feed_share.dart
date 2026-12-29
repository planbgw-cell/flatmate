import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/models/feed_item.dart';

/// Builds plain-text share payloads for a feed post.
abstract final class FeedShareHelper {
  static const baseUrl = 'https://flatmate.kr';

  /// Public web page, also opened by the app as an App Link: `/promo/{id}`
  /// for promotions (never the negative feed id), else `/feeds/{id}`.
  static String buildUrl(FeedItem item) {
    final promotionId = item.promotionId;
    return promotionId != null
        ? '$baseUrl/promo/$promotionId'
        : '$baseUrl/feeds/${item.id}';
  }

  /// Three-line body: brand+category+title, neighborhood, public web URL.
  static String buildText(FeedItem item) {
    final category = item.isPromotion
        ? item.promotionBadgeLabel
        : item.category == FeedCategory.all
            ? FeedCategory.market.label
            : item.category.label;
    final lines = <String>[
      '[플랫메이트 · $category] ${item.title}',
      if (item.neighborhood.trim().isNotEmpty) item.neighborhood.trim(),
      buildUrl(item),
    ];
    return lines.join('\n');
  }
}

/// Returns the [ShareResult] after presenting the system share sheet.
typedef FeedShareLauncher = Future<ShareResult> Function(String text);

/// Overridden in tests to record shared text without opening the sheet.
final feedShareLauncherProvider = Provider<FeedShareLauncher>((ref) {
  return (text) => SharePlus.instance.share(ShareParams(text: text));
});

/// Presents the share sheet. Dismiss is silent; failures show a SnackBar.
Future<void> shareFeed(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
) async {
  final text = FeedShareHelper.buildText(item);
  try {
    final result = await ref.read(feedShareLauncherProvider)(text);
    if (result.status == ShareResultStatus.dismissed) return;
    if (result.status == ShareResultStatus.unavailable && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('공유를 완료하지 못했어요.')),
      );
    }
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('공유를 완료하지 못했어요.')),
    );
  }
}
