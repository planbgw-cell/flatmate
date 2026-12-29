import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../domain/notice.dart';
import '../providers/notice_provider.dart';
import 'notice_detail_screen.dart';

/// Notice opened by id (push / 알림함). No detail API: finds it in the list.
class NoticeByIdPage extends ConsumerStatefulWidget {
  const NoticeByIdPage({super.key, required this.noticeId});

  static const missingMessage = '삭제되었거나 찾을 수 없는 공지예요.';

  final int noticeId;

  @override
  ConsumerState<NoticeByIdPage> createState() => _NoticeByIdPageState();
}

class _NoticeByIdPageState extends ConsumerState<NoticeByIdPage> {
  late Future<Notice?> _future = _load();

  Future<Notice?> _load() async {
    final notices = await ref.read(noticeRepositoryProvider).getNotices();
    for (final notice in notices) {
      if (notice.id == widget.noticeId) return notice;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Notice?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: const Text('공지사항')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final notice = snapshot.data;
        if (notice != null) return NoticeDetailScreen(notice: notice);
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('공지사항')),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  snapshot.hasError
                      ? '공지사항을 불러오지 못했어요.'
                      : NoticeByIdPage.missingMessage,
                  key: const ValueKey('notice-by-id-missing'),
                  style: AppTypography.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (snapshot.hasError)
                  OutlinedButton(
                    onPressed: () => setState(() => _future = _load()),
                    child: const Text('다시 시도'),
                  )
                else
                  OutlinedButton(
                    key: const ValueKey('notice-by-id-list'),
                    onPressed: () =>
                        context.pushReplacement(RouteNames.notices),
                    child: const Text('공지사항 목록'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
