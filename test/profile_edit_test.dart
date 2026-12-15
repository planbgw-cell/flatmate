import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/network/api_exception.dart';
import 'package:flatmate_app/features/auth/data/mappers/auth_mapper.dart';
import 'package:flatmate_app/features/auth/data/repositories/mock_auth_repository.dart';
import 'package:flatmate_app/features/auth/domain/nickname_rules.dart';
import 'package:flatmate_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flatmate_app/features/auth/presentation/screens/profile_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('NicknameRules', () {
    test('normalizes whitespace and validates charset/length', () {
      expect(NicknameRules.normalize('  금생  여수  '), '금생 여수');
      expect(NicknameRules.validate('a'), isNotNull);
      expect(NicknameRules.validate('ab'), isNull);
      expect(NicknameRules.validate('ok_name-1'), isNull);
      expect(NicknameRules.validate('bad!'), isNotNull);
      expect(NicknameRules.validate('a' * 51), isNotNull);
    });
  });

  test('authUserFromJson resolves relative profile_image URLs', () {
    final user = authUserFromJson({
      'id': 1,
      'email': 'a@b.c',
      'nickname': '이웃',
      'profile_image': '/static/images/p.png',
    });
    final base = Uri.parse(AppConfig.resolve().apiBaseUrl);
    expect(user.profileImage, isNotNull);
    expect(user.profileImage, startsWith('${base.scheme}://${base.host}'));
    expect(user.profileImage, endsWith('/static/images/p.png'));
    expect(
      authUserFromJson({
        'id': 1,
        'email': 'a@b.c',
        'nickname': '이웃',
        'profile_image': null,
      }).profileImage,
      isNull,
    );
  });

  group('auth profile updates', () {
    late MockAuthRepository repo;
    late ProviderContainer container;

    setUp(() async {
      repo = MockAuthRepository();
      final tokens = TokenStorage();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          tokenStorageProvider.overrideWithValue(tokens),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.notifier).login(
            email: 'qa@example.com',
            password: 'password123',
          );
    });

    test('updateNickname updates authProvider', () async {
      final user =
          await container.read(authProvider.notifier).updateNickname('새닉네임');
      expect(user.nickname, '새닉네임');
      expect(container.read(authProvider).value?.nickname, '새닉네임');
    });

    test('duplicate nickname throws 409', () async {
      await expectLater(
        () => container.read(authProvider.notifier).updateNickname('taken'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 409),
        ),
      );
    });

    test('wrong current password throws 400', () async {
      // Seed an account with a known password via signup+login path.
      final seeded = MockAuthRepository();
      await seeded.signup(
        email: 'pw@example.com',
        password: 'oldpass12',
        nickname: '비번유저',
      );
      await seeded.login(email: 'pw@example.com', password: 'oldpass12');
      await expectLater(
        () => seeded.changePassword(
          currentPassword: 'wrongpass',
          newPassword: 'newpass12',
          newPasswordConfirm: 'newpass12',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 400),
        ),
      );
    });
  });

  testWidgets('profile edit screen shows nickname save control', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(MockAuthRepository()),
          tokenStorageProvider.overrideWithValue(TokenStorage()),
        ],
        child: const MaterialApp(home: ProfileEditScreen()),
      ),
    );
    await tester.pump(); // first frame
    await tester.pump(); // auth async settle

    expect(find.text('프로필 수정'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-edit-nickname-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-edit-password-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-edit-pick-image')), findsOneWidget);
  });
}
