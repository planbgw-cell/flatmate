import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Widget-test stand-in for [NaverMap]: no platform view, movable camera, and
/// marker widgets laid out with a simple equirectangular projection.
class MapAroundTestSurface extends StatelessWidget {
  const MapAroundTestSurface({
    super.key,
    required this.centerLat,
    required this.centerLng,
    required this.zoom,
    required this.applyMove,
    required this.markers,
    this.circle,
  });

  final double centerLat;
  final double centerLng;
  final double zoom;

  /// Invoked by widget tests (and the host screen) to change camera/zoom.
  final void Function(double lat, double lng, double zoom) applyMove;

  final List<MapAroundTestMarker> markers;
  final MapAroundTestCircle? circle;

  void move(double lat, double lng, double nextZoom) =>
      applyMove(lat, lng, nextZoom);

  /// Rough meters-per-pixel at [zoom] near mid-latitudes (Web-Mercator-ish).
  static double metersPerPixel(double zoom, double lat) {
    final cosLat = math.cos(lat * math.pi / 180).clamp(0.2, 1.0);
    return 156543.03392 * cosLat / math.pow(2.0, zoom);
  }

  static Offset project({
    required double lat,
    required double lng,
    required double centerLat,
    required double centerLng,
    required double zoom,
    required Size size,
  }) {
    final mpp = metersPerPixel(zoom, centerLat);
    final dxM = (lng - centerLng) *
        111320.0 *
        math.cos(centerLat * math.pi / 180);
    final dyM = (lat - centerLat) * 110540.0;
    return Offset(
      size.width / 2 + dxM / mpp,
      size.height / 2 - dyM / mpp,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return ColoredBox(
          color: AppColors.surface,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (circle != null)
                CustomPaint(
                  size: size,
                  painter: _CirclePainter(
                    center: project(
                      lat: circle!.lat,
                      lng: circle!.lng,
                      centerLat: centerLat,
                      centerLng: centerLng,
                      zoom: zoom,
                      size: size,
                    ),
                    radiusPx: circle!.radiusM /
                        metersPerPixel(zoom, centerLat),
                    color: circle!.color,
                    borderColor: circle!.borderColor,
                  ),
                ),
              for (final marker in markers)
                _positionedMarker(marker, size),
            ],
          ),
        );
      },
    );
  }

  Widget _positionedMarker(MapAroundTestMarker marker, Size size) {
    final pos = project(
      lat: marker.lat,
      lng: marker.lng,
      centerLat: centerLat,
      centerLng: centerLng,
      zoom: zoom,
      size: size,
    );
    return Positioned(
      key: marker.key,
      left: pos.dx - marker.width / 2 + marker.alignOffset.dx,
      top: pos.dy - marker.height / 2 + marker.alignOffset.dy,
      width: marker.width,
      height: marker.height,
      child: marker.child,
    );
  }
}

class MapAroundTestMarker {
  const MapAroundTestMarker({
    required this.key,
    required this.lat,
    required this.lng,
    required this.width,
    required this.height,
    required this.child,
    this.alignOffset = Offset.zero,
  });

  final Key key;
  final double lat;
  final double lng;
  final double width;
  final double height;
  final Widget child;
  final Offset alignOffset;
}

class MapAroundTestCircle {
  const MapAroundTestCircle({
    required this.lat,
    required this.lng,
    required this.radiusM,
    required this.color,
    required this.borderColor,
  });

  final double lat;
  final double lng;
  final double radiusM;
  final Color color;
  final Color borderColor;
}

class _CirclePainter extends CustomPainter {
  _CirclePainter({
    required this.center,
    required this.radiusPx,
    required this.color,
    required this.borderColor,
  });

  final Offset center;
  final double radiusPx;
  final Color color;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (radiusPx <= 0 || !radiusPx.isFinite) return;
    canvas.drawCircle(center, radiusPx, Paint()..color = color);
    canvas.drawCircle(
      center,
      radiusPx,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _CirclePainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radiusPx != radiusPx ||
      oldDelegate.color != color ||
      oldDelegate.borderColor != borderColor;
}
