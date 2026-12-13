import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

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

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(_viewType);
  }

  @override
  void dispose() {
    _wheelTimer?.cancel();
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
    oshiGlobe.setPins(_viewType, jsonEncode(widget.pins), widget.themeColorHex);
  }

  @override
  void didUpdateWidget(covariant GlobeMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pins != widget.pins ||
        oldWidget.themeColorHex != widget.themeColorHex)
      _syncPins();
    if (oldWidget.interactive != widget.interactive) {
      oshiGlobe.setPointerEvents(_viewType, widget.interactive);
    }
  }

  @override
  Widget build(BuildContext context) {
    _register();
    return Listener(
      onPointerDown: (_) {
        _dragging = false;
        _pointerMovement = 0;
      },
      onPointerMove: (event) {
        _pointerMovement += event.delta.dx.abs() + event.delta.dy.abs();
        if (_pointerMovement > 3) {
          if (!_dragging) {
            _dragging = true;
            widget.onInteractionStart?.call();
          }
        }
      },
      onPointerUp: (_) {
        if (_dragging) widget.onInteractionEnd?.call();
        _dragging = false;
        _pointerMovement = 0;
      },
      onPointerCancel: (_) {
        if (_dragging) widget.onInteractionEnd?.call();
        _dragging = false;
        _pointerMovement = 0;
      },
      onPointerSignal: (PointerSignalEvent event) {
        if (event is PointerScrollEvent) {
          widget.onInteractionStart?.call();
          _wheelTimer?.cancel();
          _wheelTimer = Timer(const Duration(milliseconds: 180), () {
            widget.onInteractionEnd?.call();
          });
        }
      },
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
