import '../models/auth_user.dart';

/// Auth API contract (`/auth/signup`, `/auth/login`, `/auth/me`,
/// `/auth/location`, profile edit endpoints).
abstract class AuthRepository {
  /// [locationId] becomes the user's 대표 동네 (`locations.id`).
  Future<AuthUser> signup({
    required String email,
    required String password,
    required String nickname,
    int? locationId,
  });

  Future<AuthSession> login({
    required String email,
    required String password,
  });

  /// Current user for the stored JWT (includes `primary_location`).
  Future<AuthUser> getMe();

  /// `PATCH /auth/location` — change the 대표 동네.
  Future<AuthUser> updateLocation(int locationId);

  /// `PATCH /auth/nickname` — returns updated [AuthUser].
  Future<AuthUser> updateNickname(String nickname);

  /// `PUT /auth/profile-image` multipart field `file` — returns updated user.
  Future<AuthUser> updateProfileImage(String filePath);

  /// `POST /auth/password` — `204` keeps the current session tokens.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String newPasswordConfirm,
  });
}
