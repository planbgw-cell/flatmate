import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/config/app_config.dart';
import '../../../../app/routes/route_names.dart';
import '../../../../core/maps/naver_map_bootstrap.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../feed/domain/models/feed_item.dart';
import '../../../location/domain/models/location_item.dart';
import '../../../location/presentation/providers/location_provider.dart';
import '../../../places/domain/models/local_place.dart';
import '../../domain/map_browse_mode.dart';
import '../../domain/map_feed_group.dart';
import '../../domain/map_marker_cluster.dart';
import '../providers/map_around_provider.dart';
import '../widgets/map_category_icon_bar.dart';
import '../widgets/map_cluster_badge.dart';
import '../widgets/map_feed_carousel.dart';
import '../widgets/map_feed_marker.dart';
import '../widgets/map_place_card.dart';
import '../widgets/map_place_marker.dart';
import '../widgets/map_place_search_overlay.dart';

/// Tab — 동네지도: feed pins or nearby places on Naver Map
/// (FlutterMap stub when [mapTilesEnabledProvider] is false for tests).
class MapAroundScreen extends ConsumerStatefulWidget {
  const MapAroundScreen({super.key});

  @override
  ConsumerState<MapAroundScreen> createState() => _MapAroundScreenState();
}

class _MapAroundScreenState extends ConsumerState<MapAroundScreen>
    with SingleTickerProviderStateMixin {
  static const _zoom = 14.0;
  static const _focusZoom = 15.0;
  static const _viewportMargin = 0.15;

  /// Map drag beyond this offers "이 지역 재검색".
  static const _researchKm = 0.3;

  final _mapController = MapController();
  final _pageController = PageController(viewportFraction: 0.88);

  NaverMapController? _naver;
  int _overlaySeq = 0;

  late final LatLng _initialCenter;
  late final double _initialZoom;
  late LatLng _cachedCenter;
  late double _cachedZoom;
  bool _mapReady = false;
  bool _showResearch = false;
  bool _searching = false;
  bool _useNativeMap = true;

  List<MapOverlayItem> _overlays = const [];
  Map<String, MapFeedGroup> _feedById = const {};
  Map<String, LocalPlace> _placeById = const {};

  AnimationController? _camAnim;

  @override
  void initState() {
    super.initState();
    final focus = ref.read(mapFocusProvider);
    final focusAt = focus == null ? null : feedPosition(focus);
    final dong = ref.read(currentLocationProvider);
    _initialCenter = focusAt == null
        ? LatLng(dong.latitude, dong.longitude)
        : LatLng(focusAt.lat, focusAt.lng);
    _initialZoom = focusAt == null ? _zoom : _focusZoom;
    _cachedCenter = _initialCenter;
    _cachedZoom = _initialZoom;
    if (focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus(focus));
    }
  }

  Future<void> _applyFocus(FeedItem item) async {
    if (!mounted) return;
    ref.read(mapFocusProvider.notifier).state = null;
    final position = feedPosition(item);
    if (position == null) return;
    _moveTo(position.lat, position.lng, zoom: _focusZoom);
    setState(() {
      _searching = true;
      _showResearch = false;
    });
    await ref.read(mapAroundProvider.notifier).focus(item);
    if (!mounted) return;
    setState(() => _searching = false);
    _rebuildOverlays();
    if (_pageController.hasClients) _pageController.jumpToPage(0);
  }

  @override
  void dispose() {
    _camAnim?.dispose();
    _mapController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  LatLng get _cameraCenter {
    if (_useNativeMap) return _cachedCenter;
    return _mapController.camera.center;
  }

  double get _cameraZoom {
    if (_useNativeMap) return _cachedZoom;
    return _mapController.camera.zoom;
  }

  Future<void> _refreshNaverCameraCache() async {
    final c = _naver;
    if (c == null) return;
    try {
      final pos = await c.getCameraPosition();
      _cachedCenter = LatLng(pos.target.latitude, pos.target.longitude);
      _cachedZoom = pos.zoom;
    } catch (_) {
      // Keep last known cache.
    }
  }

  void _moveTo(double lat, double lng, {double? zoom}) {
    if (!_mapReady) return;
    if (_useNativeMap) {
      final c = _naver;
      if (c == null) return;
      final nextZoom = zoom ?? _cachedZoom;
      _cachedCenter = LatLng(lat, lng);
      _cachedZoom = nextZoom;
      final update = NCameraUpdate.scrollAndZoomTo(
        target: NLatLng(lat, lng),
        zoom: nextZoom,
      );
      update.setReason(NCameraUpdateReason.developer);
      c.updateCamera(update);
      _rebuildOverlays();
      return;
    }
    _mapController.move(
      LatLng(lat, lng),
      zoom ?? _mapController.camera.zoom,
    );
    _rebuildOverlays();
  }

  Future<void> _animateTo(
    double lat,
    double lng, {
    required double zoom,
  }) async {
    if (!_mapReady) return;
    if (_useNativeMap) {
      final c = _naver;
      if (c == null) return;
      _cachedCenter = LatLng(lat, lng);
      _cachedZoom = zoom;
      final update = NCameraUpdate.scrollAndZoomTo(
        target: NLatLng(lat, lng),
        zoom: zoom,
      );
      update.setAnimation(
        animation: NCameraAnimation.easing,
        duration: const Duration(milliseconds: 250),
      );
      update.setReason(NCameraUpdateReason.developer);
      await c.updateCamera(update);
      if (mounted) _rebuildOverlays();
      return;
    }

    _camAnim?.stop();
    _camAnim?.dispose();
    final from = _mapController.camera.center;
    final fromZoom = _mapController.camera.zoom;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _camAnim = controller;
    final curved = CurvedAnimation(parent: controller, curve: Curves.easeOut);
    void tick() {
      final t = curved.value;
      _mapController.move(
        LatLng(
          from.latitude + (lat - from.latitude) * t,
          from.longitude + (lng - from.longitude) * t,
        ),
        fromZoom + (zoom - fromZoom) * t,
      );
    }

    curved.addListener(tick);
    await controller.forward();
    curved.removeListener(tick);
    controller.dispose();
    if (_camAnim == controller) _camAnim = null;
    if (mounted) _rebuildOverlays();
  }

  Future<void> _rebuildOverlays() async {
    if (!_mapReady || !mounted) return;
    final around = ref.read(mapAroundProvider).value;
    if (around == null) {
      if (_overlays.isNotEmpty) {
        setState(() {
          _overlays = const [];
          _feedById = const {};
          _placeById = const {};
        });
      }
      if (_useNativeMap) await _pushNaverOverlays(around: null);
      return;
    }

    final zoom = _cameraZoom;
    final bounds = await _usableViewportBounds();
    final List<MapClusterPoint> points;
    if (around.mode.isFeeds) {
      _feedById = {for (final g in around.groups) g.id: g};
      _placeById = const {};
      points = [
        for (final g in around.groups)
          MapClusterPoint(id: g.id, lat: g.latitude, lng: g.longitude),
      ];
    } else {
      _placeById = {for (final p in around.places) p.placeId: p};
      _feedById = const {};
      points = [
        for (final p in around.places)
          MapClusterPoint(id: p.placeId, lat: p.lat, lng: p.lng),
      ];
    }
    var next = clusterMapPoints(points: points, zoom: zoom, bounds: bounds);
    // Degenerate camera bounds (common in early layout / tests) would hide
    // every pin — fall back to clustering without a viewport filter.
    if (next.isEmpty && points.isNotEmpty && bounds != null) {
      next = clusterMapPoints(points: points, zoom: zoom);
    }
    if (!mounted) return;
    setState(() => _overlays = next);
    if (_useNativeMap) await _pushNaverOverlays(around: around);
  }

  Future<MapLatLngBounds?> _usableViewportBounds() async {
    if (_useNativeMap) {
      final c = _naver;
      if (c == null) return null;
      try {
        final b = await c.getContentBounds();
        if (!(b.northLatitude > b.southLatitude) ||
            b.eastLongitude == b.westLongitude) {
          return null;
        }
        if ((b.northLatitude - b.southLatitude).abs() < 1e-9) return null;
        return MapLatLngBounds(
          south: b.southLatitude,
          west: b.westLongitude,
          north: b.northLatitude,
          east: b.eastLongitude,
        ).padded(_viewportMargin);
      } catch (_) {
        return null;
      }
    }

    final b = _mapController.camera.visibleBounds;
    if (!(b.north > b.south) || !(b.east != b.west)) return null;
    if ((b.north - b.south).abs() < 1e-9) return null;
    return MapLatLngBounds(
      south: b.south,
      west: b.west,
      north: b.north,
      east: b.east,
    ).padded(_viewportMargin);
  }

  Future<void> _pushNaverOverlays({required MapAroundState? around}) async {
    final c = _naver;
    if (c == null || !_useNativeMap) return;
    final seq = ++_overlaySeq;
    final mode = around?.mode ?? MapBrowseMode.feeds;
    final selectedGroup = around?.selectedGroup;
    final selectedPlace = around?.selectedPlace;
    final circleRadiusM = around == null
        ? 0.0
        : mode.isFeeds
            ? MapAroundNotifier.radiusKm * 1000
            : mode.isSearch
                ? MapAroundNotifier.searchRadiusM.toDouble()
                : MapAroundNotifier.placesRadiusM.toDouble();

    final overlays = <NAddableOverlay>{};
    if (around != null && circleRadiusM > 0) {
      overlays.add(
        NCircleOverlay(
          id: 'search-radius',
          center: NLatLng(around.centerLat, around.centerLng),
          radius: circleRadiusM,
          color: AppColors.primary.withValues(alpha: 0.06),
          outlineColor: AppColors.primary.withValues(alpha: 0.45),
          outlineWidth: 1.5,
        ),
      );
    }

    for (final item in _overlays) {
      switch (item) {
        case MapOverlayCluster():
          final marker = NMarker(
            id: 'cluster-${item.lat.toStringAsFixed(5)}-'
                '${item.lng.toStringAsFixed(5)}-${item.count}',
            position: NLatLng(item.lat, item.lng),
            caption: NOverlayCaption(
              text: '${item.count}',
              textSize: 14,
              color: Colors.white,
              haloColor: AppColors.primary,
            ),
            iconTintColor: AppColors.primary,
          );
          marker.setOnTapListener((_) => _onClusterTap(item));
          overlays.add(marker);
        case MapOverlayPin(:final id, :final lat, :final lng):
          if (mode.isFeeds) {
            final group = _feedById[id];
            if (group == null) continue;
            final lead = group.items.first;
            final color = MapFeedMarker.colorFor(lead);
            final count = group.items.length;
            final label = count > 1 ? '$count건' : markerLabel(lead);
            final selected = group == selectedGroup;
            final marker = NMarker(
              id: 'feed-$id',
              position: NLatLng(lat, lng),
              caption: NOverlayCaption(
                text: label,
                textSize: selected ? 13 : 12,
                color: selected ? Colors.white : color,
                haloColor: selected ? color : Colors.white,
              ),
              iconTintColor: color,
            );
            marker.setOnTapListener((_) => _onMarkerTap(group));
            overlays.add(marker);
          } else {
            final place = _placeById[id];
            if (place == null) continue;
            final color = MapPlaceMarker.colorFor(place.category);
            final selected = place.placeId == selectedPlace?.placeId;
            final marker = NMarker(
              id: 'place-$id',
              position: NLatLng(lat, lng),
              caption: NOverlayCaption(
                text: place.name.length <= 10
                    ? place.name
                    : '${place.name.substring(0, 9)}…',
                textSize: selected ? 13 : 12,
                color: selected ? Colors.white : color,
                haloColor: selected ? color : Colors.white,
              ),
              iconTintColor: color,
            );
            marker.setOnTapListener((_) => _onPlaceTap(place));
            overlays.add(marker);
          }
      }
    }

    if (!mounted || seq != _overlaySeq) return;
    await c.clearOverlays();
    if (!mounted || seq != _overlaySeq) return;
    if (overlays.isNotEmpty) await c.addOverlayAll(overlays);
  }

  void _onClusterTap(MapOverlayCluster cluster) {
    final zoom = math.max(_cameraZoom + 2.0, _focusZoom);
    _animateTo(cluster.lat, cluster.lng, zoom: zoom);
  }

  void _onMapEvent(MapEvent event) {
    final userMoveEnded = event is MapEventMoveEnd ||
        event is MapEventFlingAnimationEnd ||
        event is MapEventDoubleTapZoomEnd;
    // Programmatic MapController.move (tests / non-animated) — not drag ticks.
    final controllerMove = event is MapEventMove &&
        event.source == MapEventSource.mapController &&
        _camAnim == null;
    if (!userMoveEnded && !controllerMove) return;
    _rebuildOverlays();
    if (!userMoveEnded) return;
    _updateResearchChip(_cameraCenter);
  }

  Future<void> _onNaverCameraIdle() async {
    await _refreshNaverCameraCache();
    if (!mounted) return;
    _rebuildOverlays();
    _updateResearchChip(_cachedCenter);
  }

  void _updateResearchChip(LatLng center) {
    final current = ref.read(mapAroundProvider).value;
    if (current == null) return;
    final movedKm = LocationItem.distanceKmBetween(
      current.centerLat,
      current.centerLng,
      center.latitude,
      center.longitude,
    );
    final show = movedKm >= _researchKm;
    if (show != _showResearch) setState(() => _showResearch = show);
  }

  Future<void> _search(double lat, double lng) async {
    setState(() {
      _searching = true;
      _showResearch = false;
    });
    await ref.read(mapAroundProvider.notifier).searchAt(lat, lng);
    if (!mounted) return;
    setState(() => _searching = false);
    _rebuildOverlays();
  }

  Future<void> _researchHere() async {
    if (!_mapReady) return;
    final center = _cameraCenter;
    await _search(center.latitude, center.longitude);
  }

  Future<void> _recenter() async {
    final dong = ref.read(currentLocationProvider);
    _moveTo(dong.latitude, dong.longitude, zoom: _zoom);
    await _search(dong.latitude, dong.longitude);
  }

  Future<void> _onModeChanged(MapBrowseMode mode) async {
    setState(() {
      _searching = true;
      _showResearch = false;
    });
    await ref.read(mapAroundProvider.notifier).setMode(mode);
    if (!mounted) return;
    setState(() => _searching = false);
    _rebuildOverlays();
  }

  Future<void> _openPlaceSearch() async {
    final center = _mapReady ? _cameraCenter : _initialCenter;
    final result = await MapPlaceSearchOverlay.open(
      context,
      lat: center.latitude,
      lng: center.longitude,
    );
    if (!mounted || result == null) return;
    ref.read(mapAroundProvider.notifier).applySearch(
          query: result.query,
          places: result.places,
          selected: result.selected,
          centerLat: center.latitude,
          centerLng: center.longitude,
        );
    _moveTo(result.selected.lat, result.selected.lng, zoom: _focusZoom);
    setState(() => _showResearch = false);
  }

  Future<void> _clearPlaceSearch() async {
    setState(() {
      _searching = true;
      _showResearch = false;
    });
    await ref.read(mapAroundProvider.notifier).clearSearch();
    if (!mounted) return;
    setState(() => _searching = false);
    _rebuildOverlays();
  }

  void _onMarkerTap(MapFeedGroup group) {
    ref.read(mapAroundProvider.notifier).select(group);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_pageController.hasClients) return;
      if ((_pageController.page ?? 0).round() != 0) {
        _pageController.animateToPage(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
    if (_useNativeMap) _rebuildOverlays();
  }

  void _onPlaceTap(LocalPlace place) {
    ref.read(mapAroundProvider.notifier).selectPlace(place);
    _moveTo(place.lat, place.lng);
  }

  void _onPageChanged(List<FeedItem> items, int index) {
    if (index >= items.length) return;
    final item = items[index];
    ref.read(mapAroundProvider.notifier).selectFeed(item.id);
    final position = feedPosition(item);
    if (position != null) _moveTo(position.lat, position.lng);
  }

  void _open(FeedItem item) => context.push(RouteNames.feedDetail, extra: item);

  List<Marker> _buildFlutterMarkers({
    required MapBrowseMode mode,
    required MapFeedGroup? selectedGroup,
    required LocalPlace? selectedPlace,
  }) {
    final markers = <Marker>[];
    for (final item in _overlays) {
      switch (item) {
        case MapOverlayCluster():
          markers.add(
            Marker(
              key: ValueKey(
                'map-cluster-${item.lat.toStringAsFixed(5)}-'
                '${item.lng.toStringAsFixed(5)}-${item.count}',
              ),
              point: LatLng(item.lat, item.lng),
              width: MapClusterBadge.width,
              height: MapClusterBadge.height,
              alignment: Alignment.center,
              child: MapClusterBadge(
                count: item.count,
                onTap: () => _onClusterTap(item),
              ),
            ),
          );
        case MapOverlayPin(:final id, :final lat, :final lng):
          if (mode.isFeeds) {
            final group = _feedById[id];
            if (group == null) continue;
            markers.add(
              Marker(
                key: ValueKey('map-marker-${group.id}'),
                point: LatLng(lat, lng),
                width: MapFeedMarker.width,
                height: MapFeedMarker.height,
                alignment: Alignment.topCenter,
                child: MapFeedMarker(
                  group: group,
                  selected: group == selectedGroup,
                  onTap: () => _onMarkerTap(group),
                ),
              ),
            );
          } else {
            final place = _placeById[id];
            if (place == null) continue;
            markers.add(
              Marker(
                key: ValueKey('map-place-${place.placeId}'),
                point: LatLng(lat, lng),
                width: MapPlaceMarker.width,
                height: MapPlaceMarker.height,
                alignment: Alignment.topCenter,
                child: MapPlaceMarker(
                  place: place,
                  selected: place.placeId == selectedPlace?.placeId,
                  onTap: () => _onPlaceTap(place),
                ),
              ),
            );
          }
      }
    }
    return markers;
  }

  Widget _buildMapSurface({
    required MapAroundState? around,
    required MapBrowseMode mode,
    required MapFeedGroup? selectedGroup,
    required LocalPlace? selectedPlace,
    required double circleRadiusM,
  }) {
    if (!_useNativeMap) {
      return FlutterMap(
        key: const ValueKey('map-around'),
        mapController: _mapController,
        options: MapOptions(
          initialCenter: _initialCenter,
          initialZoom: _initialZoom,
          minZoom: 8,
          maxZoom: 18,
          backgroundColor: AppColors.surface,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapReady: () {
            _mapReady = true;
            _rebuildOverlays();
          },
          onMapEvent: _onMapEvent,
        ),
        children: [
          if (around != null)
            CircleLayer(
              circles: [
                CircleMarker(
                  point: LatLng(around.centerLat, around.centerLng),
                  radius: circleRadiusM,
                  useRadiusInMeter: true,
                  color: AppColors.primary.withValues(alpha: 0.06),
                  borderColor: AppColors.primary.withValues(alpha: 0.45),
                  borderStrokeWidth: 1.5,
                ),
              ],
            ),
          MarkerLayer(
            markers: _buildFlutterMarkers(
              mode: mode,
              selectedGroup: selectedGroup,
              selectedPlace: selectedPlace,
            ),
          ),
        ],
      );
    }

    if (!NaverMapBootstrap.isUsable) {
      return ColoredBox(
        key: const ValueKey('map-around'),
        color: AppColors.surface,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(
              NaverMapBootstrap.authError ??
                  '네이버 지도를 불러올 수 없어요. Client ID·패키지 등록을 확인해 주세요.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
          ),
        ),
      );
    }

    return NaverMap(
      key: const ValueKey('map-around'),
      options: NaverMapViewOptions(
        initialCameraPosition: NCameraPosition(
          target: NLatLng(_initialCenter.latitude, _initialCenter.longitude),
          zoom: _initialZoom,
        ),
        minZoom: 8,
        maxZoom: 18,
        rotationGesturesEnable: false,
        tiltGesturesEnable: false,
      ),
      onMapReady: (controller) async {
        _naver = controller;
        _mapReady = true;
        await _refreshNaverCameraCache();
        if (mounted) _rebuildOverlays();
      },
      onCameraIdle: () {
        _onNaverCameraIdle();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dong = ref.watch(currentLocationProvider);
    final aroundAsync = ref.watch(mapAroundProvider);
    final around = aroundAsync.value;
    _useNativeMap = ref.watch(mapTilesEnabledProvider);
    final mode = around?.mode ?? MapBrowseMode.feeds;

    ref.listen(mapFocusProvider, (previous, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus(next));
    });
    ref.listen(currentLocationProvider, (previous, next) {
      _moveTo(next.latitude, next.longitude, zoom: _zoom);
      if (_showResearch) setState(() => _showResearch = false);
    });
    ref.listen(mapAroundProvider, (previous, next) {
      final before = previous?.value;
      final after = next.value;
      final newSearch = after != null &&
          (before == null ||
              before.centerLat != after.centerLat ||
              before.centerLng != after.centerLng ||
              before.mode != after.mode);
      if (newSearch && _pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      if (after != before) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _rebuildOverlays();
        });
      }
      final message = after?.message;
      if (message != null && message != before?.message && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
          ref.read(mapAroundProvider.notifier).clearMessage();
        });
      }
    });

    final selectedGroup = around?.selectedGroup;
    final selectedPlace = around?.selectedPlace;
    final loading = _searching || (aroundAsync.isLoading && around == null);
    final circleRadiusM = mode.isFeeds
        ? MapAroundNotifier.radiusKm * 1000
        : mode.isSearch
            ? MapAroundNotifier.searchRadiusM.toDouble()
            : MapAroundNotifier.placesRadiusM.toDouble();
    final searchQuery = mode.searchQuery;
    final showAuthBanner = _useNativeMap &&
        (AppConfig.naverMapClientId.isEmpty ||
            NaverMapBootstrap.authError != null);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('동네지도 · ${dong.dongName}', style: AppTypography.header2),
        actions: [
          IconButton(
            key: const ValueKey('map-search-button'),
            icon: const Icon(
              Icons.search,
              color: AppColors.textPrimary,
              size: 26,
            ),
            onPressed: _openPlaceSearch,
          ),
        ],
      ),
      body: Column(
        children: [
          MapCategoryIconBar(
            mode: mode,
            onChanged: _onModeChanged,
          ),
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
                _buildMapSurface(
                  around: around,
                  mode: mode,
                  selectedGroup: selectedGroup,
                  selectedPlace: selectedPlace,
                  circleRadiusM: circleRadiusM,
                ),
                if (loading)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (searchQuery != null)
                  Positioned(
                    top: AppSpacing.sm,
                    left: AppSpacing.md,
                    right: AppSpacing.md,
                    child: Center(
                      child: ActionChip(
                        key: const ValueKey('map-search-clear-badge'),
                        avatar: const Icon(Icons.close, size: 16),
                        label: Text(
                          '‘$searchQuery’ 검색 결과 · 초기화',
                          style: AppTypography.badgeText,
                        ),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: AppColors.primary),
                        onPressed: _searching ? null : _clearPlaceSearch,
                      ),
                    ),
                  )
                else if (_showResearch)
                  Positioned(
                    top: AppSpacing.sm,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: FilledButton.icon(
                        key: const ValueKey('map-research'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.primary,
                          elevation: 3,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: _searching ? null : _researchHere,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('이 지역 재검색'),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: AppSpacing.md,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          right: AppSpacing.md,
                          bottom: AppSpacing.sm,
                        ),
                        child: FloatingActionButton.small(
                          key: const ValueKey('map-recenter'),
                          heroTag: 'map-recenter',
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.primary,
                          tooltip: '내 동네로',
                          onPressed: _searching ? null : _recenter,
                          child: const Icon(Icons.my_location),
                        ),
                      ),
                      _bottom(aroundAsync, around),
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

  Widget _bottom(AsyncValue<MapAroundState> aroundAsync, MapAroundState? around) {
    if (around == null) {
      if (!aroundAsync.hasError) return const SizedBox.shrink();
      final error = aroundAsync.error;
      return _InfoCard(
        text: error is ApiException ? error.message : '주변 정보를 불러오지 못했어요.',
        actionLabel: '다시 시도',
        onAction: () => ref.invalidate(mapAroundProvider),
      );
    }
    if (!around.mode.isFeeds) {
      final place = around.selectedPlace;
      if (around.places.isEmpty) {
        return _InfoCard(
          key: const ValueKey('map-places-empty'),
          text: around.message ?? '이 지역에 결과가 없어요. 지도를 옮긴 뒤 재검색해 보세요.',
        );
      }
      if (place == null) return const SizedBox.shrink();
      return MapPlaceCard(place: place);
    }
    if (around.items.isEmpty) {
      return const _InfoCard(
        key: ValueKey('map-empty'),
        text: '주변 3km 안에 게시글이 없어요.',
      );
    }
    return MapFeedCarousel(
      controller: _pageController,
      items: around.items,
      selectedId: around.selectedId,
      onPageChanged: (index) => _onPageChanged(around.items, index),
      onOpen: _open,
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    super.key,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Material(
        color: AppColors.cardBackground,
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(child: Text(text, style: AppTypography.bodyMedium)),
              if (actionLabel != null)
                TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ),
        ),
      ),
    );
  }
}
