import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../feed/presentation/feed_actions.dart';
import '../../domain/models/chat_room.dart';
import '../../domain/repositories/chat_socket.dart';
import '../providers/chat_provider.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_product_header.dart';

class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({
    super.key,
    required this.roomId,
    this.fallbackRoom,
  });

  final String roomId;
  final ChatRoom? fallbackRoom;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(chatMessagesProvider(widget.roomId).notifier).send(text);
      _controller.clear();
      setState(() {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : '메시지 전송에 실패했습니다.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _onPlus() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('사진 첨부'),
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('사진 첨부는 곧 연결됩니다.')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('위치 공유'),
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('위치 공유는 곧 연결됩니다.')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    });
  }

  Future<void> _onMore(ChatRoom? room) async {
    if (room == null) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('chat-menu-report'),
              leading: const Icon(Icons.flag_outlined),
              title: const Text('신고하기'),
              onTap: () => Navigator.pop(context, 'report'),
            ),
            ListTile(
              key: const ValueKey('chat-menu-block'),
              leading: const Icon(Icons.block, color: AppColors.error),
              title: const Text(
                '상대방 차단하기',
                style: TextStyle(color: AppColors.error),
              ),
              onTap: () => Navigator.pop(context, 'block'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;

    switch (action) {
      case 'report':
        if (!await ensureSession(context, ref) || !mounted) return;
        if (room.feedItemId.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('연결된 게시글이 없어 신고할 수 없어요.')),
          );
          return;
        }
        await reportFeedIdWithSheet(context, ref, room.feedItemId);
      case 'block':
        if (!await ensureSession(context, ref) || !mounted) return;
        if (room.opponentUserId.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('상대방 정보를 확인할 수 없어요.')),
          );
          return;
        }
        final blocked = await blockUserWithConfirm(
          context,
          ref,
          userId: room.opponentUserId,
          displayName: room.opponentName,
        );
        if (!blocked || !mounted) return;
        context.go(RouteNames.chat);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roomAsync = ref.watch(chatRoomProvider(widget.roomId));
    final messagesAsync = ref.watch(chatMessagesProvider(widget.roomId));
    ref.listen(chatMessagesProvider(widget.roomId), (prev, next) {
      next.whenData((_) => _scrollToBottom());
    });
    final room = roomAsync.value ?? widget.fallbackRoom;
    final canSend = _controller.text.trim().isNotEmpty && !_sending;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(room?.opponentName ?? '채팅', style: AppTypography.header2),
            _ConnectionLabel(
              status: ref
                  .read(chatMessagesProvider(widget.roomId).notifier)
                  .socketStatus,
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('chat-more'),
            icon: const Icon(Icons.more_vert),
            onPressed: () => _onMore(room),
          ),
        ],
      ),
      body: Column(
        children: [
          if (room != null)
            ChatProductHeader(
              room: room,
              onTap: room.feedItemId.isEmpty
                  ? null
                  : () => context.push(
                        RouteNames.feedDetailPath(room.feedItemId),
                      ),
            ),
          Expanded(
            child: messagesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Text(
                  e is ApiException ? e.message : '메시지를 불러오지 못했습니다.',
                  style: AppTypography.bodyMedium,
                ),
              ),
              data: (messages) {
                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    return ChatBubble(message: messages[index]);
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              decoration: const BoxDecoration(
                color: AppColors.background,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _onPlus,
                    icon: const Icon(Icons.add_circle_outline),
                    color: AppColors.textSecondary,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: '메시지 보내기',
                        hintStyle: AppTypography.bodyMedium,
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: canSend ? _send : null,
                    icon: Icon(
                      Icons.send_rounded,
                      color: canSend
                          ? AppColors.primary
                          : AppColors.textDisabled,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionLabel extends StatelessWidget {
  const _ConnectionLabel({required this.status});

  final ValueListenable<ChatSocketStatus>? status;

  @override
  Widget build(BuildContext context) {
    final listenable = status;
    if (listenable == null) return const SizedBox.shrink();
    return ValueListenableBuilder<ChatSocketStatus>(
      valueListenable: listenable,
      builder: (context, value, _) {
        final (label, color) = switch (value) {
          ChatSocketStatus.connected => ('실시간 연결됨', AppColors.statusSuccess),
          ChatSocketStatus.connecting => ('연결 중…', AppColors.textHint),
          ChatSocketStatus.disconnected => ('연결 끊김 · 재연결 대기', AppColors.textHint),
        };
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(label, style: AppTypography.caption.copyWith(color: color)),
          ],
        );
      },
    );
  }
}
