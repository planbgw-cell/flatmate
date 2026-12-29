import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../di/injection.dart';
import '../network/api_client.dart';

const playStoreUrl =
    'https://play.google.com/store/apps/details?id=com.flatmate.flatmate_app';

const defaultUpdateMessage = '새로운 버전이 있습니다. 업데이트 후 이용해 주세요.';

enum UpdateKind { none, optional, force }

/// `GET /app/version` body.
class AppVersionInfo {
  const AppVersionInfo({
    this.minSupportedVersionCode,
    this.latestVersionCode,
    this.forceUpdate = false,
    this.message,
    this.storeUrl,
  });

  factory AppVersionInfo.fromJson(Map<String, dynamic> json) {
    int? asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '');
    }

    final message = json['message']?.toString().trim();
    final store = json['store_url']?.toString().trim();
    return AppVersionInfo(
      minSupportedVersionCode: asInt(json['min_supported_version_code']),
      latestVersionCode: asInt(json['latest_version_code']),
      forceUpdate: json['force_update'] == true,
      message: message == null || message.isEmpty ? null : message,
      storeUrl: store == null || store.isEmpty ? null : store,
    );
  }

  final int? minSupportedVersionCode;
  final int? latestVersionCode;
  final bool forceUpdate;
  final String? message;
  final String? storeUrl;

  String get displayMessage => message ?? defaultUpdateMessage;

  String get resolvedStoreUrl => storeUrl ?? playStoreUrl;
}

/// Force when below the minimum or the server says so; optional when below
/// the latest and not forced. A missing number is ignored.
UpdateKind decideUpdate(int versionCode, AppVersionInfo info) {
  final min = info.minSupportedVersionCode;
  if (info.forceUpdate || (min != null && versionCode < min)) {
    return UpdateKind.force;
  }
  final latest = info.latestVersionCode;
  if (latest != null && versionCode < latest) return UpdateKind.optional;
  return UpdateKind.none;
}

class AppUpdatePrompt {
  const AppUpdatePrompt(this.kind, this.info);

  final UpdateKind kind;
  final AppVersionInfo info;
}

/// Reads the installed build, asks the server, and remembers a dismissed
/// recommended update. Any failure means no prompt.
class AppUpdateChecker {
  AppUpdateChecker({
    ApiClient? api,
    Future<int?> Function()? versionCode,
    SharedPreferences? prefs,
    bool? android,
  }) {
    _api = api;
    _versionCode = versionCode;
    _prefs = prefs;
    _android = android;
  }

  static const timeout = Duration(seconds: 4);
  static const dismissedKey = 'update_dismissed_latest_code';

  ApiClient? _api;
  Future<int?> Function()? _versionCode;
  SharedPreferences? _prefs;
  bool? _android;

  SharedPreferences? get _store =>
      _prefs ??
      (sl.isRegistered<SharedPreferences>() ? sl<SharedPreferences>() : null);

  Future<AppUpdatePrompt?> check() async {
    try {
      final android = _android ?? (!kIsWeb && Platform.isAndroid);
      if (!android) return null;
      final code = await (_versionCode ?? _installedCode)();
      if (code == null) return null;
      final api = _api ?? (sl.isRegistered<ApiClient>() ? sl<ApiClient>() : null);
      if (api == null) return null;
      final response = await api
          .get<dynamic>(
            '/app/version',
            queryParameters: {'platform': 'android', 'version_code': code},
            options: Options(
              connectTimeout: timeout,
              receiveTimeout: timeout,
              sendTimeout: timeout,
            ),
          )
          .timeout(timeout);
      final data = response.data;
      if (data is! Map) return null;
      final info = AppVersionInfo.fromJson(Map<String, dynamic>.from(data));
      final kind = decideUpdate(code, info);
      if (kind == UpdateKind.none) return null;
      if (kind == UpdateKind.optional) {
        final latest = info.latestVersionCode;
        final dismissed = _store?.getInt(dismissedKey);
        if (latest != null && dismissed != null && dismissed >= latest) {
          return null;
        }
      }
      return AppUpdatePrompt(kind, info);
    } catch (e) {
      debugPrint('Update check skipped: $e');
      return null;
    }
  }

  Future<void> dismissOptional(int latestVersionCode) async {
    await _store?.setInt(dismissedKey, latestVersionCode);
  }

  static Future<int?> _installedCode() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber);
  }
}
