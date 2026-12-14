import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:ui_web' as ui_web;

import 'package:http/http.dart' as http;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';

@JS('oshiGlobe')
extension type OshiGlobe(JSObject _) implements JSObject {
  external JSObject createElement(
    String viewId,
    double lat,
    double lng,
    double zoom,
    JSFunction onMapClick,
    JSFunction onPinClick,
  );
  external void setPins(String viewId, String pinsJson, String themeColorHex);
  external void flyTo(String viewId, double lat, double lng, double zoom);
  external void setPointerEvents(String viewId, bool enabled);
  external void getCurrentPosition(JSFunction onSuccess, JSFunction onError);
}

@JS('window.oshiGlobe')
external OshiGlobe get oshiGlobe;

class GlobeMapController {
  static const double minZoom = 2.0;
  static const double maxZoom = 18.0;
  String? _viewId;
  void _attach(String viewId) => _viewId = viewId;
  void flyTo(double lat, double lng, {double zoom = 12.5}) {
    final clampedZoom = zoom.clamp(minZoom, maxZoom).toDouble();
    if (_viewId != null) oshiGlobe.flyTo(_viewId!, lat, lng, clampedZoom);
  }

  static Future<({double lat, double lng})?> getCurrentPosition() async {
    final completer = Completer<({double lat, double lng})?>();
    void onSuccess(JSNumber lat, JSNumber lng) {
      completer.complete((lat: lat.toDartDouble, lng: lng.toDartDouble));
    }

    void onError() => completer.complete(null);
    oshiGlobe.getCurrentPosition(onSuccess.toJS, onError.toJS);
    return completer.future;
  }
}

class GlobeMapWidget extends StatefulWidget {
  final GlobeMapController? controller;
  final double initialLat;
  final double initialLng;
  final double initialZoom;
  final double? currentLat;
  final double? currentLng;
  final double? homeLat;
  final double? homeLng;
  final List<dynamic> pins;
  final String themeColorHex;
  final bool interactive;
  final void Function(double lat, double lng) onMapTap;
  final void Function(Map<String, dynamic> pin) onPinTap;
  final VoidCallback? onInteractionStart;
  final VoidCallback? onInteractionEnd;

  const GlobeMapWidget({
    super.key,
    this.controller,
    required this.initialLat,
    required this.initialLng,
    required this.initialZoom,
    this.currentLat,
    this.currentLng,
    this.homeLat,
    this.homeLng,
    required this.pins,
    required this.themeColorHex,
    this.interactive = true,
    required this.onMapTap,
    required this.onPinTap,
    this.onInteractionStart,
    this.onInteractionEnd,
  });

  @override
  State<GlobeMapWidget> createState() => _GlobeMapWidgetState();
}

class _GlobeMapWidgetState extends State<GlobeMapWidget> {
  static const tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const tileAttribution = '© OpenStreetMap contributors';
  static const overpassUrl = 'https://overpass-api.de/api/interpreter';
  static const overpassFallbackUrl =
      'https://overpass.kumi.systems/api/interpreter';
  static final Map<String, List<dynamic>> _overpassCache = {};
  Timer? _overpassDebounce;
  double _lastZoom = 0;
  double get _initialZoom => widget.initialZoom
      .clamp(GlobeMapController.minZoom, GlobeMapController.maxZoom)
      .toDouble();
  static int _nextInstanceId = 0;
  late final int _instanceId = _nextInstanceId++;
  late final String _viewType = 'oshi-globe-$_instanceId';
  bool _registered = false;
  bool _dragging = false;
  double _pointerMovement = 0;
  Timer? _wheelTimer;
  Timer? _dragEndTimer;
  int _pointerCount = 0;
  final Map<int, Offset> _activePointers = {};
  final Map<int, Offset> _pointerDownPositions = {};
  double _pinchDistance = 0;
  Offset _pinchMidpoint = Offset.zero;
  late double _centerLat = widget.initialLat;
  late double _centerLng = widget.initialLng;
  late double _zoom = _initialZoom;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(_viewType);
  }

  @override
  void dispose() {
    _wheelTimer?.cancel();
    _dragEndTimer?.cancel();
    _overpassDebounce?.cancel();
    super.dispose();
  }

  void _register() {
    if (_registered) return;
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (viewId) {
      final mapClick = ((double lat, double lng) {
        if (widget.interactive) widget.onMapTap(lat, lng);
      }).toJS;
      final pinClick = ((JSNumber id, JSBoolean isOfficial) {
        for (final item in widget.pins) {
          final pin = item as Map<String, dynamic>;
          if ((pin['id'] as num).toInt() == id.toDartInt &&
              (pin['is_official'] == true) == isOfficial.toDart) {
            widget.onPinTap(pin);
            break;
          }
        }
      }).toJS;
      final div = oshiGlobe.createElement(
        _viewType,
        widget.initialLat,
        widget.initialLng,
        _initialZoom,
        mapClick,
        pinClick,
      );
      _syncPins();
      oshiGlobe.setPointerEvents(_viewType, widget.interactive);
      return div;
    });
    _registered = true;
  }

  void _syncPins() {
    final pins = widget.pins
        .map((pin) => Map<String, dynamic>.from(pin as Map))
        .toList();
    if (widget.currentLat != null && widget.currentLng != null) {
      pins.add({
        'id': -2147483647,
        'latitude': widget.currentLat,
        'longitude': widget.currentLng,
        'place_name': '現在地',
        'is_official': false,
        'is_self': true,
        'marker_type': 'current_location',
        'is_current_location': true,
        'marker_color': '#1A73E8',
        'marker_shape': 'current_location',
        'marker_icon': 'person',
        'marker_label': '',
      });
    }
    if (widget.homeLat != null && widget.homeLng != null) {
      pins.add({
        'id': -2147483646,
        'latitude': widget.homeLat,
        'longitude': widget.homeLng,
        'place_name': '自宅',
        'is_official': false,
        'is_home': true,
        'marker_color': '#F59E0B',
        'marker_shape': 'home',
        'marker_icon': 'home',
        'marker_label': '自宅',
      });
    }
    oshiGlobe.setPins(_viewType, jsonEncode(pins), widget.themeColorHex);
    _scheduleOverpass();
  }

  void _scheduleOverpass() {
    _lastZoom = _initialZoom;
    _overpassDebounce?.cancel();
    if (_lastZoom < 13.0) return;
    _overpassDebounce = Timer(
      const Duration(milliseconds: 350),
      _fetchOverpass,
    );
  }

  Future<void> _fetchOverpass() async {
    final lat = widget.initialLat;
    final lng = widget.initialLng;
    const radius = 0.018;
    final south = lat - radius;
    final north = lat + radius;
    final west = lng - radius;
    final east = lng + radius;
    final grid = '${lat.toStringAsFixed(2)},${lng.toStringAsFixed(2)},13';
    if (_overpassCache.containsKey(grid)) {
      oshiGlobe.setPins(
        _viewType,
        jsonEncode([
          ...widget.pins.map((pin) => Map<String, dynamic>.from(pin as Map)),
          ..._overpassCache[grid]!,
        ]),
        widget.themeColorHex,
      );
      return;
    }
    final query =
        '[out:json][timeout:12];('
        'node["railway"~"station|halt|subway_entrance"]($south,$west,$north,$east);'
        'way["railway"="station"]($south,$west,$north,$east);'
        'node["public_transport"="station"]($south,$west,$north,$east);'
        'node["amenity"~"theatre|cinema|cafe|restaurant|arts_centre"]($south,$west,$north,$east);'
        'node["tourism"~"museum|attraction|viewpoint"]($south,$west,$north,$east);'
        'way["building"]["name"]($south,$west,$north,$east);'
        ');out center 60;';
    try {
      var res = await http
          .post(
            Uri.parse(overpassUrl),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: 'data=${Uri.encodeQueryComponent(query)}',
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        res = await http
            .post(
              Uri.parse(overpassFallbackUrl),
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded',
              },
              body: 'data=${Uri.encodeQueryComponent(query)}',
            )
            .timeout(const Duration(seconds: 12));
      }
      if (res.statusCode != 200) return;
      final data =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final elements = (data['elements'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final markers = elements
          .map((element) {
            final tags = element['tags'] as Map<String, dynamic>? ?? {};
            final elementLat =
                (element['lat'] as num?)?.toDouble() ??
                (element['center']?['lat'] as num?)?.toDouble();
            final elementLng =
                (element['lon'] as num?)?.toDouble() ??
                (element['center']?['lon'] as num?)?.toDouble();
            final name = tags['name']?.toString();
            final isStation =
                tags['railway'] == 'station' ||
                tags['railway'] == 'halt' ||
                tags['railway'] == 'subway_entrance' ||
                tags['public_transport'] == 'station';
            return {
              'id': -1000000 - (element['id'] as num).toInt(),
              'latitude': elementLat,
              'longitude': elementLng,
              'place_name': name ?? (isStation ? '駅' : '建物・ランドマーク'),
              'is_official': false,
              'marker_kind': isStation ? 'station' : 'building',
              'marker_label': name,
            };
          })
          .where(
            (marker) =>
                marker['latitude'] != null && marker['longitude'] != null,
          )
          .toList();
      _overpassCache[grid] = markers;
      if (!mounted) return;
      oshiGlobe.setPins(
        _viewType,
        jsonEncode([
          ...widget.pins.map((pin) => Map<String, dynamic>.from(pin as Map)),
          ...markers,
        ]),
        widget.themeColorHex,
      );
    } catch (_) {
      return;
    }
  }

  @override
  void didUpdateWidget(covariant GlobeMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pins != widget.pins ||
        oldWidget.currentLat != widget.currentLat ||
        oldWidget.currentLng != widget.currentLng ||
        oldWidget.homeLat != widget.homeLat ||
        oldWidget.homeLng != widget.homeLng ||
        oldWidget.themeColorHex != widget.themeColorHex)
      _syncPins();
    if (oldWidget.interactive != widget.interactive) {
      oshiGlobe.setPointerEvents(_viewType, widget.interactive);
    }
  }

  double _wrapLng(double lng) {
    var wrapped = lng;
    while (wrapped > 180.0) {
      wrapped -= 360.0;
    }
    while (wrapped < -180.0) {
      wrapped += 360.0;
    }
    return wrapped;
  }

  double _latFromMercatorY(double y, double worldPixels) {
    final mercator = math.pi - (2.0 * math.pi * y / worldPixels);
    final sinhMercator = (math.exp(mercator) - math.exp(-mercator)) / 2.0;
    return (180.0 / math.pi) * math.atan(sinhMercator);
  }

  void _panByPixels(double dx, double dy) {
    final worldPixels = 256.0 * math.pow(2.0, _zoom).toDouble();
    final dLng = -(dx / worldPixels) * 360.0;
    final mercatorY =
        (0.5 -
            math.log(
                  (1.0 + math.sin(_centerLat * math.pi / 180.0)) /
                      (1.0 - math.sin(_centerLat * math.pi / 180.0)),
                ) /
                (4.0 * math.pi)) *
        worldPixels;
    final nextLat = _latFromMercatorY(
      mercatorY + dy,
      worldPixels,
    ).clamp(-85.0, 85.0).toDouble();
    final nextLng = _wrapLng(_centerLng + dLng);

    setState(() {
      _centerLat = nextLat;
      _centerLng = nextLng;
    });
    oshiGlobe.flyTo(_viewType, _centerLat, _centerLng, _zoom);
  }

  ({double lat, double lng}) _tapToLatLng(Offset localPosition) {
    final renderObject = context.findRenderObject();
    final size = renderObject is RenderBox ? renderObject.size : Size.zero;
    final worldPixels = 256.0 * math.pow(2.0, _zoom).toDouble();
    final centerX = ((_centerLng + 180.0) / 360.0) * worldPixels;
    final centerLatSin = math.sin(_centerLat * math.pi / 180.0);
    final centerY =
        (0.5 -
            math.log((1.0 + centerLatSin) / (1.0 - centerLatSin)) /
                (4.0 * math.pi)) *
        worldPixels;
    final worldX = centerX + (localPosition.dx - size.width / 2.0);
    var lng = (worldX / worldPixels * 360.0) - 180.0;
    lng = _wrapLng(lng);
    final worldY = centerY + (localPosition.dy - size.height / 2.0);
    final lat = _latFromMercatorY(
      worldY,
      worldPixels,
    ).clamp(-85.0, 85.0).toDouble();
    return (lat: lat, lng: lng);
  }

  @override
  Widget build(BuildContext context) {
    _register();
    final mapListener = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (!widget.interactive) return;
        _activePointers[event.pointer] = event.position;
        _pointerDownPositions[event.pointer] = event.localPosition;
        _pointerCount++;
        if (_activePointers.length == 2) {
          final points = _activePointers.values.toList();
          _pinchDistance = (points[0] - points[1]).distance;
          _pinchMidpoint = Offset(
            (points[0].dx + points[1].dx) / 2.0,
            (points[0].dy + points[1].dy) / 2.0,
          );
        }
        if (!_dragging) {
          _dragging = true;
          _dragEndTimer?.cancel();
          widget.onInteractionStart?.call();
        }
      },
      onPointerMove: (event) {
        if (!widget.interactive || !_activePointers.containsKey(event.pointer))
          return;
        final prevPosition =
            _activePointers[event.pointer] ?? event.localPosition;
        _activePointers[event.pointer] = event.position;

        final downPosition =
            _pointerDownPositions[event.pointer] ?? event.localPosition;
        _pointerMovement = math.max(
          _pointerMovement,
          (event.localPosition - downPosition).distance,
        );

        if (_activePointers.length == 1) {
          final delta = event.position - prevPosition;
          _panByPixels(delta.dx, delta.dy);
        } else if (_activePointers.length == 2) {
          final points = _activePointers.values.toList();
          final distance = (points[0] - points[1]).distance;
          if (_pinchDistance > 0) {
            final ratio = distance / _pinchDistance;
            final nextZoom = (_zoom * ratio)
                .clamp(GlobeMapController.minZoom, GlobeMapController.maxZoom)
                .toDouble();
            final midpoint = Offset(
              (points[0].dx + points[1].dx) / 2.0,
              (points[0].dy + points[1].dy) / 2.0,
            );
            final midpointDelta = midpoint - _pinchMidpoint;
            setState(() {
              _zoom = nextZoom;
            });
            _pinchDistance = distance;
            _pinchMidpoint = midpoint;
            if (midpointDelta.distance > 0) {
              _panByPixels(midpointDelta.dx, midpointDelta.dy);
            } else {
              oshiGlobe.flyTo(_viewType, _centerLat, _centerLng, _zoom);
            }
          }
        }
      },
      onPointerUp: (event) {
        final downPosition = _pointerDownPositions[event.pointer];
        if (downPosition != null) {
          _pointerMovement = math.max(
            _pointerMovement,
            (event.localPosition - downPosition).distance,
          );
        }
        _activePointers.remove(event.pointer);
        _pointerDownPositions.remove(event.pointer);
        _pointerCount = (_pointerCount - 1).clamp(0, 10).toInt();
        if (_activePointers.isEmpty) {
          if (_pointerMovement < 6.0) {
            final latLng = _tapToLatLng(event.localPosition);
            widget.onMapTap(latLng.lat, latLng.lng);
          }
          _pointerMovement = 0;
          _pinchDistance = 0;
          _pinchMidpoint = Offset.zero;
          _dragEndTimer?.cancel();
          _dragEndTimer = Timer(const Duration(milliseconds: 80), () {
            widget.onInteractionEnd?.call();
          });
          _dragging = false;
        } else if (_activePointers.length == 1) {
          final remaining = _activePointers.values.first;
          _activePointers[_activePointers.keys.first] = remaining;
          _pinchDistance = 0;
        }
      },
      onPointerCancel: (event) {
        _activePointers.remove(event.pointer);
        _pointerDownPositions.remove(event.pointer);
        _pointerCount = 0;
        if (_dragging) {
          _pointerMovement = 0;
          _pinchDistance = 0;
          _pinchMidpoint = Offset.zero;
          _dragEndTimer?.cancel();
          _dragEndTimer = Timer(const Duration(milliseconds: 80), () {
            widget.onInteractionEnd?.call();
          });
        }
        _dragging = false;
        _pointerMovement = 0;
      },
      onPointerSignal: (PointerSignalEvent event) {
        if (event is PointerScrollEvent) {
          widget.onInteractionStart?.call();
          _wheelTimer?.cancel();
          _wheelTimer = Timer(const Duration(milliseconds: 80), () {
            widget.onInteractionEnd?.call();
          });
        }
      },
      child: HtmlElementView(viewType: _viewType),
    );
    if (tileUrl.isEmpty) {
      return mapListener;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        mapListener,
        Positioned(
          left: 8,
          bottom: 8,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                tileAttribution,
                style: const TextStyle(fontSize: 10, color: Colors.black87),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
