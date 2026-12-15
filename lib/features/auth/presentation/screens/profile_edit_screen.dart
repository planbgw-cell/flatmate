import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../post_create/data/image_picker_service.dart';
import '../../domain/nickname_rules.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_text_field.dart';

/// 마이페이지 → 프로필 수정 (닉네임 · 사진 · 비밀번호, 각각 독립 저장).
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  static const _minPasswordLength = 8;

  late final TextEditingController _nicknameController;
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _nicknameFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  final _picker = PostImagePicker();

  XFile? _pickedImage;
  bool _savingNickname = false;
  bool _uploadingImage = false;
  bool _changingPassword = false;
  bool _nicknameSeeded = false;

  @override
  void initState() {
    super.initState();
    _nicknameController = TextEditingController();
  }

  @override
  void dispose() {
    _nicknameController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _seedNicknameIfNeeded(String? nickname) {
    if (_nicknameSeeded || nickname == null) return;
    _nicknameSeeded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _nicknameController.text = nickname;
    });
  }

  Future<void> _pickImage() async {
    final picked = await _picker.pickFromGallery(limit: 1);
    if (picked.isEmpty || !mounted) return;
    setState(() => _pickedImage = picked.first);
  }

  Future<void> _uploadImage() async {
    final file = _pickedImage;
    if (file == null || _uploadingImage) return;
    setState(() => _uploadingImage = true);
    final messenger = ScaffoldMessenger.of(context);
    final previousUrl = ref.read(authProvider).value?.profileImage;
    try {
      final user =
          await ref.read(authProvider.notifier).updateProfileImage(file.path);
      // Same path overwrite or relative→absolute swap: drop both cache keys.
      for (final url in {previousUrl, user.profileImage}) {
        if (url != null && url.isNotEmpty) {
          await CachedNetworkImage.evictFromCache(url);
        }
      }
      if (!mounted) return;
      setState(() => _pickedImage = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('프로필 사진을 변경했어요.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : '프로필 사진을 올리지 못했어요.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _saveNickname() async {
    if (_savingNickname) return;
    if (!(_nicknameFormKey.currentState?.validate() ?? false)) return;
    final nickname = NicknameRules.normalize(_nicknameController.text);
    setState(() => _savingNickname = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(authProvider.notifier).updateNickname(nickname);
      if (!mounted) return;
      _nicknameController.text = nickname;
      messenger.showSnackBar(
        const SnackBar(content: Text('닉네임을 변경했어요.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : '닉네임을 변경하지 못했어요.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingNickname = false);
    }
  }

  String? _validateNewPassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return '새 비밀번호를 입력해 주세요.';
    if (v.length < _minPasswordLength) {
      return '비밀번호는 $_minPasswordLength자 이상 입력해 주세요.';
    }
    if (v == _currentPasswordController.text) {
      return '새 비밀번호는 현재 비밀번호와 달라야 해요.';
    }
    return null;
  }

  String? _validateConfirm(String? value) {
    if (value != _newPasswordController.text) {
      return '비밀번호가 일치하지 않습니다.';
    }
    return null;
  }

  Future<void> _changePassword() async {
    if (_changingPassword) return;
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;
    setState(() => _changingPassword = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(authProvider.notifier).changePassword(
            currentPassword: _currentPasswordController.text,
            newPassword: _newPasswordController.text,
            newPasswordConfirm: _confirmPasswordController.text,
          );
      if (!mounted) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      messenger.showSnackBar(
        const SnackBar(content: Text('비밀번호를 변경했어요.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : '비밀번호를 변경하지 못했어요.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _changingPassword = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).value;
    _seedNicknameIfNeeded(user?.nickname);
    final networkAvatar = user?.profileImage;

    return Scaffold(
      appBar: AppBar(title: const Text('프로필 수정')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text('프로필 사진', style: AppTypography.titleMedium),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                CircleAvatar(
                  // Key includes URL so provider rebuilds after upload.
                  key: ValueKey(
                    'profile-edit-avatar-${_pickedImage?.path ?? networkAvatar}',
                  ),
                  radius: 48,
                  backgroundColor: AppColors.primaryContainer,
                  backgroundImage: _pickedImage != null
                      ? FileImage(File(_pickedImage!.path))
                      : (networkAvatar == null || networkAvatar.isEmpty)
                          ? null
                          : CachedNetworkImageProvider(networkAvatar),
                  child: _pickedImage == null &&
                          (networkAvatar == null || networkAvatar.isEmpty)
                      ? const Icon(Icons.person,
                          size: 48, color: AppColors.primary)
                      : null,
                ),
                Material(
                  color: AppColors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('profile-edit-pick-image'),
                    customBorder: const CircleBorder(),
                    onTap: _uploadingImage ? null : _pickImage,
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.camera_alt, size: 18, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_pickedImage != null) ...[
            const SizedBox(height: AppSpacing.md),
            if (_uploadingImage)
              const Center(child: CircularProgressIndicator())
            else
              AppButton(
                key: const ValueKey('profile-edit-upload-image'),
                label: '사진 업로드',
                onPressed: _uploadImage,
              ),
          ],
          const SizedBox(height: AppSpacing.xl),
          const Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: AppSpacing.xl),
          Form(
            key: _nicknameFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AuthTextField(
                  key: const ValueKey('profile-edit-nickname'),
                  controller: _nicknameController,
                  label: '닉네임',
                  hint: '${NicknameRules.minLength}~${NicknameRules.maxLength}자',
                  autofillHints: const [AutofillHints.nickname],
                  textInputAction: TextInputAction.done,
                  validator: (v) => NicknameRules.validate(v ?? ''),
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton(
                  key: const ValueKey('profile-edit-nickname-save'),
                  label: _savingNickname ? '저장 중…' : '닉네임 저장',
                  onPressed: _savingNickname ? null : _saveNickname,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: AppSpacing.xl),
          Form(
            key: _passwordFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('비밀번호 변경', style: AppTypography.titleMedium),
                const SizedBox(height: AppSpacing.md),
                AuthTextField(
                  key: const ValueKey('profile-edit-current-password'),
                  controller: _currentPasswordController,
                  label: '현재 비밀번호',
                  obscure: true,
                  autofillHints: const [AutofillHints.password],
                  validator: (v) => (v == null || v.isEmpty)
                      ? '현재 비밀번호를 입력해 주세요.'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                AuthTextField(
                  key: const ValueKey('profile-edit-new-password'),
                  controller: _newPasswordController,
                  label: '새 비밀번호',
                  hint: '$_minPasswordLength자 이상',
                  obscure: true,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: _validateNewPassword,
                ),
                const SizedBox(height: AppSpacing.md),
                AuthTextField(
                  key: const ValueKey('profile-edit-confirm-password'),
                  controller: _confirmPasswordController,
                  label: '새 비밀번호 확인',
                  obscure: true,
                  textInputAction: TextInputAction.done,
                  validator: _validateConfirm,
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton(
                  key: const ValueKey('profile-edit-password-save'),
                  label: _changingPassword ? '변경 중…' : '비밀번호 변경',
                  onPressed: _changingPassword ? null : _changePassword,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}
