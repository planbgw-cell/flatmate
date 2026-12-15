/// Client-side nickname rules aligned with `PATCH /auth/nickname`.
abstract final class NicknameRules {
  static const minLength = 2;
  static const maxLength = 50;

  /// Hangul, Latin, digits, space, underscore, hyphen.
  static final allowedChars = RegExp(r'^[\uac00-\ud7a3a-zA-Z0-9 _-]+$');

  /// Trim ends and collapse consecutive whitespace to a single space.
  static String normalize(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// `null` when valid; otherwise a Korean error message.
  static String? validate(String raw) {
    final value = normalize(raw);
    if (value.isEmpty) return '닉네임을 입력해 주세요.';
    if (value.length < minLength) {
      return '닉네임은 $minLength자 이상 입력해 주세요.';
    }
    if (value.length > maxLength) {
      return '닉네임은 $maxLength자 이하로 입력해 주세요.';
    }
    if (!allowedChars.hasMatch(value)) {
      return '닉네임은 한글·영문·숫자·공백·_·-만 사용할 수 있어요.';
    }
    return null;
  }
}
