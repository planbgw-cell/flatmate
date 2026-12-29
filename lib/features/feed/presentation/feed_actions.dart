import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes/route_names.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../../block_report/presentation/providers/blocked_users_provider.dart';
import '../../block_report/presentation/widgets/report_sheet.dart';
import '../domain/models/feed_item.dart';
import 'providers/feed_provider.dart';

String _errorText(Object error, String fallback) =>
    error is ApiException ? error.message : fallback;

/// Shown instead of the generic 404 text for paused / expired promotions.
const promotionEndedMessage = '종료되었거나 노출이 중단된 홍보예요.';

/// A 404 on a promotion (negative id) means it is no longer shown.
bool isEndedPromotionError(Object error, String feedId) =>
    error is ApiException &&
    error.statusCode == 404 &&
    (int.tryParse(feedId) ?? 0) < 0;

/// Pushes the login screen for guests; `true` once a session exists.
Future<bool> ensureSession(BuildContext context, WidgetRef ref) async {
  if (ref.read(tokenStorageProvider).hasSession) return true;
  final loggedIn = await context.push<bool>(RouteNames.login);
  return loggedIn == true;
}

/// Heart tap: requires login (JWT), then optimistic toggle with rollback.
Future<void> toggleFeedLike(
  BuildContext context,
  WidgetRef ref,
  String feedId,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!await ensureSession(context, ref)) return;
  try {
    await ref.read(favoriteItemProvider(feedId).notifier).toggle();
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          isEndedPromotionError(e, feedId)
              ? promotionEndedMessage
              : _errorText(e, '관심 등록에 실패했어요.'),
        ),
      ),
    );
  }
}

/// 판매중 / 예약중 / 거래완료 picker; `null` when dismissed.
///
/// [category] customizes option labels (모집중 / 나눔중 / …).
Future<TradeStatus?> showTradeStatusSheet(
  BuildContext context,
  TradeStatus current, {
  FeedCategory category = FeedCategory.market,
}) {
  String label(TradeStatus status) => switch (category) {
        FeedCategory.housing || FeedCategory.job => switch (status) {
            TradeStatus.selling => '모집중',
            TradeStatus.reserved => '예약중',
            TradeStatus.completed => '모집완료',
          },
        FeedCategory.community => switch (status) {
            TradeStatus.selling => '게시중',
            TradeStatus.reserved => '예약중',
            TradeStatus.completed => '종료',
          },
        FeedCategory.market || FeedCategory.all => switch (status) {
            TradeStatus.selling =>
              category == FeedCategory.all ? status.label : '나눔중',
            TradeStatus.reserved => '예약중',
            TradeStatus.completed =>
              category == FeedCategory.all ? status.label : '나눔완료',
          },
      };

  return showModalBottomSheet<TradeStatus>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('상태 변경', style: AppTypography.header2),
          ),
          for (final status in TradeStatus.values)
            ListTile(
              key: ValueKey('trade-option-${status.code}'),
              title: Text(label(status), style: AppTypography.bodyLarge),
              trailing: status == current
                  ? const Icon(Icons.check, color: AppColors.primary)
                  : null,
              onTap: () => Navigator.pop(context, status),
            ),
        ],
      ),
    ),
  );
}

/// Author action: `PATCH /feeds/{id}/status`, then sync feed / detail lists.
Future<FeedItem?> changeTradeStatus(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
  TradeStatus status,
) async {
  if (status == item.tradeStatus) return item;
  final messenger = ScaffoldMessenger.of(context);
  final label = switch (item.category) {
    FeedCategory.housing || FeedCategory.job => switch (status) {
        TradeStatus.selling => '모집중',
        TradeStatus.reserved => '예약중',
        TradeStatus.completed => '모집완료',
      },
    FeedCategory.market => switch (status) {
        TradeStatus.selling => '나눔중',
        TradeStatus.reserved => '예약중',
        TradeStatus.completed => '나눔완료',
      },
    FeedCategory.community => switch (status) {
        TradeStatus.selling => '게시중',
        TradeStatus.reserved => '예약중',
        TradeStatus.completed => '종료',
      },
    FeedCategory.all => status.label,
  };
  try {
    final updated = await ref
        .read(feedRepositoryProvider)
        .updateTradeStatus(item.id, status);
    final merged = item.copyWith(tradeStatus: updated.tradeStatus);
    ref.read(feedOverridesProvider.notifier).update(
          (map) => {...map, item.id: merged},
        );
    ref.read(feedListProvider.notifier).patchItem(merged);
    ref.read(feedMutationTickProvider.notifier).state++;
    messenger.showSnackBar(
      SnackBar(content: Text('상태를 "$label"(으)로 바꿨어요.')),
    );
    return merged;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(_errorText(e, '상태를 바꾸지 못했어요.'))),
    );
    return null;
  }
}

/// Author action with confirmation: `DELETE /feeds/{id}`. `true` if deleted.
Future<bool> deleteFeedWithConfirm(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('게시글을 삭제할까요?'),
      content: const Text('삭제한 글은 피드와 관심목록에서 사라지고 되돌릴 수 없어요.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('취소'),
        ),
        TextButton(
          key: const ValueKey('confirm-delete'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('삭제', style: TextStyle(color: AppColors.error)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(feedRepositoryProvider).deleteFeed(item.id);
    ref.read(feedListProvider.notifier).removeItem(item.id);
    ref.read(feedOverridesProvider.notifier).update(
          (map) => {...map}..remove(item.id),
        );
    ref.read(feedMutationTickProvider.notifier).state++;
    messenger.showSnackBar(const SnackBar(content: Text('게시글을 삭제했어요.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(_errorText(e, '게시글을 삭제하지 못했어요.'))),
    );
    return false;
  }
}

/// 신고 사유 sheet → `POST /reports/feeds`. `true` if the report was filed.
Future<bool> reportFeedWithSheet(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
) async {
  final submission = await showReportSheet(context);
  if (submission == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(blockReportRepositoryProvider).reportFeed(
          item.id,
          submission.reason,
          details: submission.details,
        );
    messenger.showSnackBar(
      const SnackBar(content: Text('신고가 접수되었어요.')),
    );
    return true;
  } catch (e) {
    final duplicate = e is ApiException &&
        (e.statusCode == 400 || e.statusCode == 409);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          duplicate ? '이미 신고한 게시글입니다.' : _errorText(e, '신고하지 못했어요.'),
        ),
      ),
    );
    return false;
  }
}

Future<bool> _confirmBlock(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('이 유저를 차단할까요?'),
      content: const Text('해당 유저의 글과 채팅이 더 이상 보이지 않습니다.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('취소'),
        ),
        TextButton(
          key: const ValueKey('confirm-block'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('차단', style: TextStyle(color: AppColors.error)),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Confirmation → `POST /blocks/users`. `true` if the author is now blocked.
Future<bool> blockAuthorWithConfirm(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
) async {
  if (!await _confirmBlock(context) || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    final user = await ref.read(blockedUsersProvider.notifier).block(item);
    final name = user.nickname.isNotEmpty ? user.nickname : item.authorName;
    messenger.showSnackBar(SnackBar(content: Text('$name님을 차단했어요.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(_errorText(e, '차단하지 못했어요.'))),
    );
    return false;
  }
}

/// Chat-room block by peer id. `true` if blocked.
Future<bool> blockUserWithConfirm(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  String displayName = '',
}) async {
  if (userId.isEmpty) return false;
  if (!await _confirmBlock(context) || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    final user =
        await ref.read(blockedUsersProvider.notifier).blockUserId(userId);
    final name = user.nickname.isNotEmpty
        ? user.nickname
        : (displayName.isNotEmpty ? displayName : '상대방');
    messenger.showSnackBar(SnackBar(content: Text('$name님을 차단했어요.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(_errorText(e, '차단하지 못했어요.'))),
    );
    return false;
  }
}

/// Report the listing linked to a chat room (`POST /reports/feeds`).
Future<bool> reportFeedIdWithSheet(
  BuildContext context,
  WidgetRef ref,
  String feedId,
) async {
  if (feedId.isEmpty) return false;
  final submission = await showReportSheet(context);
  if (submission == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(blockReportRepositoryProvider).reportFeed(
          feedId,
          submission.reason,
          details: submission.details,
        );
    messenger.showSnackBar(
      const SnackBar(content: Text('신고가 접수되었어요.')),
    );
    return true;
  } catch (e) {
    final duplicate = e is ApiException &&
        (e.statusCode == 400 || e.statusCode == 409);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          duplicate ? '이미 신고한 게시글입니다.' : _errorText(e, '신고하지 못했어요.'),
        ),
      ),
    );
    return false;
  }
}
