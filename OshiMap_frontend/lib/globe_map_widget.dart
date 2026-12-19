import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';

@JS('oshiGlobe')
extension type OshiGlobe(JSObject _) implements JSObject {
  external JSObject createElement(
    String viewId,
    double lat,
    double lng,
    double zoom,
    JSFunction onMapClick,
    JSFunction onPinClick,
    JSFunction onMove,
    JSFunction onMapInteract,
  );
  external void setPins(String viewId, String pinsJson, String themeColorHex);
  external void flyTo(String viewId, double lat, double lng, double zoom);
  external void jumpTo(String viewId, double lat, double lng, double zoom);
  external void setPointerEvents(String viewId, bool enabled);
  external void recordAffinity(String category, String area);
  external void getCurrentPosition(JSFunction onSuccess, JSFunction onError);
}

@JS('window.oshiGlobe')
external OshiGlobe get oshiGlobe;

class GlobeMapController {
  static const double minZoom = 2.0;
  static const double maxZoom = 18.0;
  static double _validLat(double value) =>
      value.isFinite ? value.clamp(-85.0, 85.0).toDouble() : 0.0;
  static double _validLng(double value) =>
      value.isFinite ? value.clamp(-180.0, 180.0).toDouble() : 0.0;
  static double _validZoom(double value) =>
      value.isFinite ? value.clamp(1.0, 20.0).toDouble() : 12.5;
  String? _viewId;
  void _attach(String viewId) => _viewId = viewId;
  void flyTo(double lat, double lng, {double zoom = 12.5}) {
    final safeLat = _validLat(lat);
    final safeLng = _validLng(lng);
    final clampedZoom = _validZoom(zoom).clamp(minZoom, maxZoom).toDouble();
    if (_viewId != null) oshiGlobe.flyTo(_viewId!, safeLat, safeLng, clampedZoom);
  }

  void jumpTo(double lat, double lng, {double zoom = 12.5}) {
    final safeLat = _validLat(lat);
    final safeLng = _validLng(lng);
    final clampedZoom = _validZoom(zoom).clamp(minZoom, maxZoom).toDouble();
    if (_viewId != null) oshiGlobe.jumpTo(_viewId!, safeLat, safeLng, clampedZoom);
  }
  static void recordAffinity(String category, String area) {
    oshiGlobe.recordAffinity(category, area);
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
  final void Function(
    double lat,
    double lng,
    String featureName,
    String featureCategory,
  )?
  onFeatureTap;
  final void Function(Map<String, dynamic> pin) onPinTap;
  final VoidCallback? onInteractionStart;
  final VoidCallback? onInteractionEnd;
  final VoidCallback? onMapInteract;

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
    this.onFeatureTap,
    required this.onPinTap,
    this.onInteractionStart,
    this.onInteractionEnd,
    this.onMapInteract,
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
  Timer? _wheelTimer;
  Timer? _dragEndTimer;
  late double _centerLat = 0.0;
  late double _centerLng = 0.0;
  late double _zoom = _initialZoom;
  double _safeLat(double value) =>
      value.isFinite ? value.clamp(-85.0, 85.0).toDouble() : 0.0;
  double _safeLng(double value) =>
      value.isFinite ? value.clamp(-180.0, 180.0).toDouble() : 0.0;
  double _safeZoom(double value) =>
      value.isFinite ? value.clamp(1.0, 20.0).toDouble() : 12.5;

  @override
  void initState() {
    super.initState();
    _centerLat = _safeLat(widget.initialLat);
    _centerLng = _safeLng(widget.initialLng);
    _zoom = _safeZoom(_initialZoom);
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
      final mapClick =
          ((
                JSNumber lat,
                JSNumber lng,
                JSString featureName,
                JSString featureCategory,
              ) {
                final dartLat = lat.toDartDouble;
                final dartLng = lng.toDartDouble;
                final name = featureName.toDart;
                final category = featureCategory.toDart;
                if (!widget.interactive) return;
                if (widget.onFeatureTap != null) {
                  widget.onFeatureTap!(dartLat, dartLng, name, category);
                } else {
                  widget.onMapTap(dartLat, dartLng);
                }
              })
              .toJS;
      final move = ((JSNumber lat, JSNumber lng, JSNumber zoom) {
        _centerLat = _safeLat(lat.toDartDouble);
        _centerLng = _safeLng(lng.toDartDouble);
        _zoom = _safeZoom(zoom.toDartDouble);
        _scheduleOverpass();
      }).toJS;
      final mapInteract = (() {
        widget.onMapInteract?.call();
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
        _safeLat(widget.initialLat),
        _safeLng(widget.initialLng),
        _safeZoom(_initialZoom),
        mapClick,
        pinClick,
        move,
        mapInteract,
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
    _lastZoom = _zoom;
    _overpassDebounce?.cancel();
    if (_lastZoom < 13.5) return;
    _overpassDebounce = Timer(
      const Duration(milliseconds: 350),
      _fetchOverpass,
    );
  }

  Future<void> _fetchOverpass() async {
    final lat = _centerLat;
    final lng = _centerLng;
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

  @override
  Widget build(BuildContext context) {
    _register();
    final mapListener = IgnorePointer(
      ignoring: !widget.interactive,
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
