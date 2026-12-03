import 'package:flutter/foundation.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';

import '../../app/config/app_config.dart';

/// NCP 인증 상태. [MapAroundScreen] 배너·로그용.
class NaverMapBootstrap {
  NaverMapBootstrap._();

  /// `FlutterNaverMap().init` 성공 여부(Client ID 비어 있으면 false).
  static bool initialized = false;

  /// 인증 실패 메시지. null이면 정상(또는 아직 실패 없음).
  static String? authError;

  static bool get hasClientId => AppConfig.naverMapClientId.isNotEmpty;

  static bool get isUsable => initialized && authError == null && hasClientId;

  static Future<void> ensureInitialized() async {
    if (!hasClientId) {
      authError = 'NAVER_MAP_CLIENT_ID가 설정되지 않았습니다.';
      debugPrint(authError);
      return;
    }
    try {
      await FlutterNaverMap().init(
        clientId: AppConfig.naverMapClientId,
        onAuthFailed: (ex) {
          authError = ex.toString();
          debugPrint('Naver Map auth failed: $ex');
        },
      );
      initialized = true;
    } catch (e, st) {
      authError = e.toString();
      debugPrint('Naver Map init error: $e\n$st');
    }
  }
}
