import '../network/api_client.dart';

/// `POST` / `DELETE /devices/push-token`.
class PushTokenRepository {
  PushTokenRepository(this._api);

  final ApiClient _api;

  static const _path = '/devices/push-token';

  /// Links [token] to the signed-in user (same token → user/platform update).
  Future<void> register(String token, {required String platform}) async {
    await _api.post<dynamic>(
      _path,
      data: {'fcm_token': token, 'platform': platform},
    );
  }

  /// Logout / 알림 끄기. No auth needed; unknown tokens still answer 200.
  Future<void> release(String token) async {
    await _api.delete<dynamic>(_path, data: {'fcm_token': token});
  }
}
