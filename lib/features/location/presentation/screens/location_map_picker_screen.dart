import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/maps/naver_map_bootstrap.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../domain/models/location_item.dart';
import '../providers/location_provider.dart';

/// "지도에서 위치 선택": pan the map under a fixed center pin; when the camera
/// settles, the center is resolved to a dong via `reverse-geo`.
class LocationMapPickerScreen extends ConsumerStatefulWidget {
  const LocationMapPickerScreen({
    super.key,
    this.applySelection = true,
    this.showTiles = true,
    this.idleDebounce = const Duration(milliseconds: 400),
  });

  /// `false` (signup onboarding): only pop the picked dong as the route
  /// result instead of switching the current feed location.
  final bool applySelection;

  /// Off in widget tests (no native map / platform views).
  final bool showTiles;

  /// Wait after the last camera event before treating the map as idle.
  final Duration idleDebounce;

  @override
  ConsumerState<LocationMapPickerScreen> createState() =>
      _LocationMapPickerScreenState();
}

class _LocationMapPickerScreenState
    extends ConsumerState<LocationMapPickerScreen> {
  static const _initialZoom = 15.0;
  static const _pinSize = 48.0;

  /// Widget-test stub: pixels of downward drag ≈ this many degrees latitude.
  static const _stubDragLatPerPx = 0.00005;

  NaverMapController? _naver;
  late double _centerLat;
  late double _centerLng;
  late double _zoom;

  Timer? _idleTimer;
  int _lookupSeq = 0;
  LocationItem? _resolved;
  String? _error;
  bool _resolving = true;
  bool _locating = false;

  bool get _useNativeMap =>
      widget.showTiles && NaverMapBootstrap.isUsable;

  @override
  void initState() {
    super.initState();
    final current = ref.read(currentLocationProvider);
    _centerLat = current.latitude;
    _centerLng = current.longitude;
    _zoom = _initialZoom;
    if (!_useNativeMap) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _lookup(_centerLat, _centerLng);
      });
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  void _scheduleLookup() {
    _idleTimer?.cancel();
    if (!_resolving) setState(() => _resolving = true);
    _idleTimer = Timer(widget.idleDebounce, () {
      _lookup(_centerLat, _centerLng);
    });
  }

  Future<void> _lookup(double lat, double lng) async {
    final seq = ++_lookupSeq;
    setState(() {
      _resolving = true;
      _error = null;
    });
    try {
      final location = await ref
          .read(locationRepositoryProvider)
          .getReverseGeo(lat, lng);
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _resolved = location;
        _resolving = false;
        _error = location == null ? '이 위치의 동 정보를 찾을 수 없어요.' : null;
      });
    } catch (e) {
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _resolved = null;
        _resolving = false;
        _error = e is ApiException ? e.message : '동 정보를 불러오지 못했어요.';
      });
    }
  }

  Future<void> _refreshNaverCenter() async {
    final c = _naver;
    if (c == null) return;
    try {
      final pos = await c.getCameraPosition();
      _centerLat = pos.target.latitude;
      _centerLng = pos.target.longitude;
      _zoom = pos.zoom;
    } catch (_) {
      // Keep last known center.
    }
  }

  Future<void> _onNaverCameraIdle() async {
    await _refreshNaverCenter();
    if (!mounted) return;
    _scheduleLookup();
  }

  void _onStubPanUpdate(DragUpdateDetails details) {
    // Drag content down (positive dy) → camera center moves north.
    setState(() {
      _centerLat += details.delta.dy * _stubDragLatPerPx;
      _resolving = true;
    });
    _idleTimer?.cancel();
  }

  void _onStubPanEnd(DragEndDetails details) {
    _scheduleLookup();
  }

  Future<void> _moveToMyLocation() async {
    setState(() => _locating = true);
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(locationServiceProvider);
    try {
      final fix = await service.currentPosition();
      if (!mounted) return;
      if (!fix.isGranted) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('현재 위치를 가져오지 못했어요. 위치 권한과 GPS를 확인해 주세요.'),
            action: SnackBarAction(
              label: '설정 열기',
              onPressed: service.openAppSettings,
            ),
          ),
        );
        return;
      }
      _centerLat = fix.latitude!;
      _centerLng = fix.longitude!;
      _zoom = 16;
      if (_useNativeMap && _naver != null) {
        final update = NCameraUpdate.scrollAndZoomTo(
          target: NLatLng(_centerLat, _centerLng),
          zoom: _zoom,
        );
        update.setReason(NCameraUpdateReason.developer);
        await _naver!.updateCamera(update);
      } else {
        setState(() {});
      }
      // Programmatic moves may not emit idle; resolve explicitly.
      _scheduleLookup();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _confirm() {
    final location = _resolved;
    if (location == null) return;
    if (widget.applySelection) {
      ref.read(myLocationsProvider.notifier).select(location);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${location.fullName}으로 설정했어요.')),
      );
    }
    context.pop(location);
  }

  Widget _buildMapSurface() {
    if (_useNativeMap) {
      return NaverMap(
        key: const ValueKey('map-picker-surface'),
        options: NaverMapViewOptions(
          initialCameraPosition: NCameraPosition(
            target: NLatLng(_centerLat, _centerLng),
            zoom: _zoom,
          ),
          minZoom: 6,
          maxZoom: 18,
          rotationGesturesEnable: false,
          tiltGesturesEnable: false,
        ),
        onMapReady: (controller) async {
          _naver = controller;
          await _refreshNaverCenter();
          if (mounted) _lookup(_centerLat, _centerLng);
        },
        onCameraChange: (reason, animated) {
          if (reason == NCameraUpdateReason.gesture && !_resolving) {
            setState(() => _resolving = true);
          }
        },
        onCameraIdle: () {
          _onNaverCameraIdle();
        },
      );
    }

    return GestureDetector(
      key: const ValueKey('map-picker-surface'),
      behavior: HitTestBehavior.opaque,
      onPanUpdate: _onStubPanUpdate,
      onPanEnd: _onStubPanEnd,
      child: ColoredBox(
        color: AppColors.surface,
        child: const SizedBox.expand(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showAuthBanner =
        widget.showTiles && !NaverMapBootstrap.isUsable;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        title: Text('내 동네 위치 선택', style: AppTypography.header2),
      ),
      body: Column(
        children: [
          if (showAuthBanner)
            Material(
              color: const Color(0xFFFFF3CD),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Text(
                  NaverMapBootstrap.authError ??
                      '네이버 지도 Client ID가 없습니다. dart-define을 확인하세요.',
                  style: AppTypography.badgeText,
                ),
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: _buildMapSurface()),
                // Pin tip sits exactly on the map center.
                IgnorePointer(
                  child: Center(
                    child: Transform.translate(
                      offset: const Offset(0, -_pinSize / 2),
                      child: const Icon(
                        Icons.location_on,
                        key: ValueKey('map-picker-pin'),
                        size: _pinSize,
                        color: AppColors.primary,
                        shadows: [
                          Shadow(color: Colors.black26, blurRadius: 6),
                        ],
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: FloatingActionButton.small(
                          heroTag: 'map-picker-my-location',
                          onPressed: _locating ? null : _moveToMyLocation,
                          backgroundColor: AppColors.background,
                          foregroundColor: AppColors.textPrimary,
                          child: _locating
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.my_location),
                        ),
                      ),
                      _SelectionCard(
                        location: _resolved,
                        resolving: _resolving,
                        error: _error,
                        onConfirm: _confirm,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectionCard extends StatelessWidget {
  const _SelectionCard({
    required this.location,
    required this.resolving,
    required this.error,
    required this.onConfirm,
  });

  final LocationItem? location;
  final bool resolving;
  final String? error;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final canConfirm = !resolving && location != null;
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('현재 선택된 동', style: AppTypography.bodyMedium),
            const SizedBox(height: AppSpacing.xxs),
            SizedBox(
              height: 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: resolving
                    ? Row(
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text('위치 확인 중…', style: AppTypography.bodyLarge),
                        ],
                      )
                    : Text(
                        error ?? location!.fullName,
                        key: const ValueKey('map-picker-dong'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: error != null
                            ? AppTypography.bodyLarge.copyWith(
                                color: AppColors.error,
                              )
                            : AppTypography.header2,
                      ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: canConfirm ? onConfirm : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  '이 위치로 동 설정하기',
                  style: AppTypography.titleMedium.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
