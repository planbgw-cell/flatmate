import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_refresher.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/network/api_client.dart';
import 'package:flatmate_app/core/update/app_update.dart';
import 'package:flatmate_app/core/update/update_dialog.dart';
import 'package:flatmate_app/core/utils/external_url.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final Future<(int, Object?)> Function(RequestOptions options) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = await respond(options);
    return ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _config = AppConfig(
  environment: AppEnvironment.production,
  apiBaseUrl: 'http://api.test/api/v1',
  appName: 'Flatmate',
  useMockApi: false,
);

const _store =
    'https://play.google.com/store/apps/details?id=com.flatmate.flatmate_app';

Map<String, dynamic> _body({
  int min = 2,
  int latest = 3,
  bool force = false,
  String message = '새로운 버전이 있습니다. 업데이트 후 이용해 주세요.',
}) =>
    {
      'platform': 'android',
      'min_supported_version_code': min,
      'latest_version_code': latest,
      'latest_version_name': '1.0.2',
      'force_update': force,
      'update_available': true,
      'message': message,
      'store_url': _store,
    };

Future<(ApiClient, _Adapter)> _client(
  Future<(int, Object?)> Function(RequestOptions options) respond,
) async {
  final tokens = TokenStorage();
  final adapter = _Adapter(respond);
  final refresher = TokenRefresher(tokens: tokens, baseUrl: _config.apiBaseUrl)
    ..dio.httpClientAdapter = adapter;
  final api = ApiClient(tokens: tokens, refresher: refresher, config: _config);
  api.dio.httpClientAdapter = adapter;
  return (api, adapter);
}

AppUpdateChecker _checker(
  ApiClient api, {
  required int code,
  SharedPreferences? prefs,
}) {
  return AppUpdateChecker(
    api: api,
    versionCode: () async => code,
    prefs: prefs,
    android: true,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  group('decideUpdate', () {
    const info = AppVersionInfo(
      minSupportedVersionCode: 2,
      latestVersionCode: 3,
    );

    test('below min is force, below latest is optional, current is none', () {
      expect(decideUpdate(1, info), UpdateKind.force);
      expect(decideUpdate(2, info), UpdateKind.optional);
      expect(decideUpdate(3, info), UpdateKind.none);
    });

    test('force_update forces even when the code is current', () {
      expect(
        decideUpdate(
          3,
          const AppVersionInfo(
            minSupportedVersionCode: 2,
            latestVersionCode: 3,
            forceUpdate: true,
          ),
        ),
        UpdateKind.force,
      );
    });
  });

  group('AppUpdateChecker', () {
    test('requests platform and version_code, then classifies', () async {
      final (api, adapter) = await _client((_) async => (200, _body()));
      final checker = _checker(api, code: 2);
      final prompt = await checker.check();
      expect(adapter.requests.single.path, '/app/version');
      expect(adapter.requests.single.queryParameters, {
        'platform': 'android',
        'version_code': 2,
      });
      expect(prompt?.kind, UpdateKind.optional);
      expect(prompt?.info.resolvedStoreUrl, _store);

      expect((await _checker(api, code: 1).check())?.kind, UpdateKind.force);
      expect(await _checker(api, code: 3).check(), isNull);
    });

    test('later hides the same latest code, a newer one shows again', () async {
      final prefs = await SharedPreferences.getInstance();
      final (api, _) = await _client((_) async => (200, _body(latest: 3)));
      final checker = _checker(api, code: 2, prefs: prefs);
      expect((await checker.check())?.kind, UpdateKind.optional);
      await checker.dismissOptional(3);
      expect(await checker.check(), isNull);

      final (newer, _) = await _client((_) async => (200, _body(latest: 4)));
      expect(
        (await _checker(newer, code: 2, prefs: prefs).check())?.kind,
        UpdateKind.optional,
      );
    });

    test('force ignores a previous later tap', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(AppUpdateChecker.dismissedKey, 3);
      final (api, _) = await _client(
        (_) async => (200, _body(force: true)),
      );
      expect(
        (await _checker(api, code: 2, prefs: prefs).check())?.kind,
        UpdateKind.force,
      );
    });

    test('server error, bad body, and timeout do not prompt', () async {
      final (bad, _) = await _client((_) async => (500, {'detail': 'no'}));
      expect(await _checker(bad, code: 1).check(), isNull);

      final (text, _) = await _client((_) async => (200, 'not-json'));
      expect(await _checker(text, code: 1).check(), isNull);

      final (slow, _) = await _client((_) async {
        await Future<void>.delayed(const Duration(seconds: 5));
        return (200, _body(force: true));
      });
      expect(await _checker(slow, code: 1).check(), isNull);
    });

    test('non-Android skips the request', () async {
      final (api, adapter) = await _client((_) async => (200, _body()));
      final checker = AppUpdateChecker(
        api: api,
        versionCode: () async => 1,
        android: false,
      );
      expect(await checker.check(), isNull);
      expect(adapter.requests, isEmpty);
    });
  });

  group('dialog', () {
    Future<void> pumpPrompt(
      WidgetTester tester,
      AppUpdatePrompt prompt, {
      required List<Uri> launched,
      AppUpdateChecker? checker,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            externalUrlLauncherProvider.overrideWithValue((uri) async {
              launched.add(uri);
              return true;
            }),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUpdateDialog(
                  context,
                  prompt,
                  checker: checker,
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('force dialog ignores back and barrier, opens the store',
        (tester) async {
      final launched = <Uri>[];
      await pumpPrompt(
        tester,
        AppUpdatePrompt(
          UpdateKind.force,
          AppVersionInfo.fromJson(_body(force: true)),
        ),
        launched: launched,
      );

      expect(find.byKey(const ValueKey('update-force')), findsOneWidget);
      expect(find.text('나중에'), findsNothing);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-force')), findsOneWidget);

      final popped = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(find.byKey(const ValueKey('update-force')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-now')));
      await tester.pumpAndSettle();
      expect(launched.single.toString(), _store);
      expect(find.byKey(const ValueKey('update-force')), findsOneWidget);
    });

    testWidgets('optional later closes and remembers the latest code',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final checker = AppUpdateChecker(prefs: prefs, android: true);
      await pumpPrompt(
        tester,
        AppUpdatePrompt(
          UpdateKind.optional,
          AppVersionInfo.fromJson(_body()),
        ),
        launched: [],
        checker: checker,
      );

      expect(find.text('나중에'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('update-later')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-optional')), findsNothing);
      expect(prefs.getInt(AppUpdateChecker.dismissedKey), 3);
    });
  });
}
