import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/push/push_controller.dart';
import '../../../core/push/push_inbox.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/date_formatter.dart';

/// 인앱 알림함: pushes received on this device, newest first.
class NotificationInboxScreen extends ConsumerStatefulWidget {
  const NotificationInboxScreen({super.key});

  static const emptyMessage = '아직 받은 알림이 없어요.';

  @override
  ConsumerState<NotificationInboxScreen> createState() =>
      _NotificationInboxScreenState();
}

class _NotificationInboxScreenState
    extends ConsumerState<NotificationInboxScreen> {
  late final PushInboxNotifier _inbox = ref.read(pushInboxProvider.notifier);

  @override
  void initState() {
    super.initState();
    Future.microtask(_inbox.markAllSeen);
  }

  @override
  void dispose() {
    _inbox.markAllSeen();
    super.dispose();
  }

  Future<void> _open(PushInboxEntry entry) async {
    await _inbox.markRead(entry.id);
    if (!mounted) return;
    if (entry.target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이동할 수 없는 알림이에요.')),
      );
      return;
    }
    ref.read(pushControllerProvider.notifier).handleOpen(entry.data);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(pushInboxProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('알림')),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _inbox.reload,
        child: entries.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 120),
                  const Icon(
                    Icons.notifications_none,
                    size: 48,
                    color: AppColors.textHint,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    NotificationInboxScreen.emptyMessage,
                    key: const ValueKey('inbox-empty'),
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium,
                  ),
                ],
              )
            : ListView.separated(
                key: const ValueKey('inbox-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) => _InboxTile(
                  entry: entries[index],
                  onTap: () => _open(entries[index]),
                ),
              ),
      ),
    );
  }
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({required this.entry, required this.onTap});

  final PushInboxEntry entry;
  final VoidCallback onTap;

  IconData get _icon => switch (entry.targetType) {
        'FEED' => Icons.article_outlined,
        'PROMOTION' => Icons.campaign_outlined,
        'CHAT' => Icons.chat_bubble_outline,
        'NOTICE' => Icons.info_outline,
        _ => Icons.notifications_none,
      };

  @override
  Widget build(BuildContext context) {
    final unread = !entry.read;
    final title = entry.title ?? entry.body ?? '새 알림';
    final body = entry.title == null ? null : entry.body;
    return Material(
      color: unread ? AppColors.primaryContainer : Colors.transparent,
      child: InkWell(
        key: ValueKey('inbox-item-${entry.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.background,
                child: Icon(_icon, size: 20, color: AppColors.primary),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      key: ValueKey('inbox-title-${entry.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.titleMedium.copyWith(
                        fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                    if (body != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      DateFormatter.relative(entry.receivedAt),
                      style: AppTypography.caption,
                    ),
                  ],
                ),
              ),
              if (unread)
                Container(
                  key: ValueKey('inbox-unread-${entry.id}'),
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6, left: AppSpacing.xs),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
