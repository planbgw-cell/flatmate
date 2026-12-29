import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/feed_item.dart';
import '../feed_actions.dart';
import '../providers/feed_provider.dart';
import '../screens/feed_detail_screen.dart';

/// Id-based entry (`/feed/detail/:id`, `/share/feed/:id`, push taps) — loads
/// then shows [FeedDetailScreen]. Negative ids are promotions
/// (`GET /promotions/{id}`).
class FeedDetailPage extends ConsumerStatefulWidget {
  const FeedDetailPage({super.key, required this.feedId});

  final String feedId;

  @override
  ConsumerState<FeedDetailPage> createState() => _FeedDetailPageState();
}

class _FeedDetailPageState extends ConsumerState<FeedDetailPage> {
  late final Future<FeedItem?> _future =
      ref.read(feedRepositoryProvider).fetchById(widget.feedId);

  bool get _isPromotion => (int.tryParse(widget.feedId) ?? 0) < 0;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<FeedItem?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final item = snapshot.data;
        if (item == null) {
          return Scaffold(
            appBar: AppBar(title: Text(_isPromotion ? '홍보' : '상세')),
            body: Center(
              child: Text(
                _isPromotion
                    ? promotionEndedMessage
                    : '게시글을 찾을 수 없습니다. (${widget.feedId})',
                key: const ValueKey('detail-page-missing'),
              ),
            ),
          );
        }
        return FeedDetailScreen(item: item);
      },
    );
  }
}
