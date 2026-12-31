import 'package:flatmate_app/core/common_widgets/share_arrow_icon.dart';
import 'package:flatmate_app/features/feed/domain/models/feed_item.dart';
import 'package:flatmate_app/features/feed/presentation/feed_share.dart';
import 'package:flatmate_app/features/feed/presentation/screens/feed_detail_screen.dart';
import 'package:flatmate_app/features/feed/presentation/widgets/feed_card_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

FeedItem _item({
  String id = '42',
  String title = '원룸 단기임대',
  String neighborhood = '정자동',
  FeedCategory category = FeedCategory.housing,
}) =>
    FeedItem(
      id: id,
      title: title,
      neighborhood: neighborhood,
      postedAt: DateTime(2026, 12, 1),
      priceOrCondition: '월 50만',
      thumbnailUrl: '',
      likeCount: 0,
      chatCount: 0,
      category: category,
      badges: const [],
      isBumped: false,
    );

void main() {
  group('FeedShareHelper', () {
    test('buildUrl uses the public web path', () {
      expect(
        FeedShareHelper.buildUrl(_item(id: '99')),
        'https://flatmate.kr/feeds/99',
      );
    });

    test('promotion shares /promo/{id}, never the negative feed id', () {
      expect(
        FeedShareHelper.buildText(_item(id: '-2', title: '블록타운 홍보')),
        '[플랫메이트 · 홍보] 블록타운 홍보\n'
        '정자동\n'
        'https://flatmate.kr/promo/2',
      );
    });

    test('buildText uses unified category labels', () {
      expect(
        FeedShareHelper.buildText(_item(category: FeedCategory.housing)),
        '[플랫메이트 · 룸메·주거] 원룸 단기임대\n'
        '정자동\n'
        'https://flatmate.kr/feeds/42',
      );
      expect(
        FeedShareHelper.buildText(
          _item(
            id: '7',
            title: '편의점 알바',
            neighborhood: '야탑동',
            category: FeedCategory.job,
          ),
        ),
        '[플랫메이트 · 일자리·알바] 편의점 알바\n'
        '야탑동\n'
        'https://flatmate.kr/feeds/7',
      );
      expect(
        FeedShareHelper.buildText(
          _item(
            id: '3',
            title: '책상 나눔',
            neighborhood: '이매동',
            category: FeedCategory.market,
          ),
        ),
        '[플랫메이트 · 나눔·공유] 책상 나눔\n'
        '이매동\n'
        'https://flatmate.kr/feeds/3',
      );
      expect(
        FeedShareHelper.buildText(
          _item(
            id: '5',
            title: '벚꽃축제',
            neighborhood: '분당동',
            category: FeedCategory.community,
          ),
        ),
        '[플랫메이트 · 축제·나들이] 벚꽃축제\n'
        '분당동\n'
        'https://flatmate.kr/feeds/5',
      );
    });

    test('omits blank neighborhood lines', () {
      expect(
        FeedShareHelper.buildText(_item(neighborhood: '  ')),
        '[플랫메이트 · 룸메·주거] 원룸 단기임대\n'
        'https://flatmate.kr/feeds/42',
      );
    });
  });

  group('share UI', () {
    testWidgets('detail AppBar share launches the share text', (tester) async {
      final shared = <String>[];
      final item = _item();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedShareLauncherProvider.overrideWithValue((text) async {
              shared.add(text);
              return const ShareResult('', ShareResultStatus.dismissed);
            }),
          ],
          child: MaterialApp(home: FeedDetailScreen(item: item)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('공유하기'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('detail-share')),
          matching: find.byType(ShareArrowIcon),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.reply_rounded), findsWidgets);
      expect(find.byIcon(Icons.ios_share_rounded), findsNothing);
      expect(find.text('공유'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('detail-share')));
      await tester.pumpAndSettle();

      expect(shared, [FeedShareHelper.buildText(item)]);
    });

    testWidgets('detail ⋮ 공유하기 launches the share text', (tester) async {
      final shared = <String>[];
      final item = _item();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedShareLauncherProvider.overrideWithValue((text) async {
              shared.add(text);
              return const ShareResult('', ShareResultStatus.dismissed);
            }),
          ],
          child: MaterialApp(home: FeedDetailScreen(item: item)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('detail-more')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('menu-share')),
          matching: find.byType(ShareArrowIcon),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('menu-share')));
      await tester.pumpAndSettle();

      expect(shared, [FeedShareHelper.buildText(item)]);
    });

    testWidgets('feed card ⋮ 공유하기 launches the share text', (tester) async {
      final shared = <String>[];
      final item = _item(id: '88', category: FeedCategory.market);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedShareLauncherProvider.overrideWithValue((text) async {
              shared.add(text);
              return const ShareResult('', ShareResultStatus.dismissed);
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: FeedCardItem(item: item, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('feed-more-${item.id}')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(ValueKey('feed-menu-share-${item.id}')),
          matching: find.byType(ShareArrowIcon),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(ValueKey('feed-menu-share-${item.id}')));
      await tester.pumpAndSettle();

      expect(shared, [FeedShareHelper.buildText(item)]);
    });
  });
}
