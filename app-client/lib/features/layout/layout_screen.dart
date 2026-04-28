import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' as ll;

import 'dart:async';
import '../../core/providers.dart';
import '../../domain/area.dart';
import 'canvas_state.dart';

enum _Tool {
  propertyLot,
  building,
  soil,
  bedBox,
  fence,
  irrigation,
  plant,
}

enum _GeometryType { polygon, polyline, point, none }

class _CanvasFeature {
  const _CanvasFeature({
    required this.id,
    required this.tool,
    required this.geometryType,
    required this.points,
    required this.color,
    required this.properties,
  });

  final String id;
  final _Tool tool;
  final _GeometryType geometryType;
  final List<ll.LatLng> points;
  final Color color;
  final Map<String, String> properties;

  _CanvasFeature copyWith({
    List<ll.LatLng>? points,
    Map<String, String>? properties,
  }) {
    return _CanvasFeature(
      id: id,
      tool: tool,
      geometryType: geometryType,
      points: points ?? this.points,
      color: color,
      properties: properties ?? this.properties,
    );
  }
}

class _VertexHit {
  const _VertexHit({
    required this.featureId,
    required this.vertexIndex,
    required this.isDraft,
  });

  final String? featureId;
  final int vertexIndex;
  final bool isDraft;
}

class _FeatureHit {
  const _FeatureHit({required this.featureId});

  final String featureId;
}

enum _TransformHandleType { scale, rotate }

class _TransformHandleHit {
  const _TransformHandleHit({
    required this.featureId,
    required this.type,
  });

  final String featureId;
  final _TransformHandleType type;
}

class _SoilStrokeLayerData {
  const _SoilStrokeLayerData({
    required this.points,
    required this.diameter,
  });

  final List<ll.LatLng> points;
  final double diameter;
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? const Color(0xFF0B1220) : const Color(0xFFE5E7EB);

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: compact ? 46 : 88,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 0 : 10,
            vertical: compact ? 8 : 10,
          ),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFA5B4FC) : const Color(0xFF334155),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? const Color(0xFFA5B4FC) : const Color(0xFF475569),
            ),
          ),
          child: compact
              ? Icon(icon, color: foreground, size: 20)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: foreground, size: 20),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class LayoutScreen extends ConsumerStatefulWidget {
  const LayoutScreen({super.key});

  @override
  ConsumerState<LayoutScreen> createState() => _LayoutScreenState();
}

class _LayoutScreenState extends ConsumerState<LayoutScreen> {
  static const _defaultCenter = ll.LatLng(37.7749, -122.4194);
  static const _vertexHitRadius = 14.0;
  static const _featureHitRadius = 12.0;
  static const _dragThreshold = 8.0;
  static const _doubleTapWindow = Duration(milliseconds: 320);
  static const _doubleTapDistance = 20.0;
  static const _angleSnapStep = math.pi / 12;
  static const _vertexSnapRadius = 18.0;
  static const _segmentLabelMinPixels = 90.0;
  static const _areaLabelMinBoundsWidth = 110.0;
  static const _areaLabelMinBoundsHeight = 68.0;
  static const _areaLabelMinBoundsArea = 7200.0;
  static const _soilBrushMinDiameterPx = 10.0;
  static const _soilBrushMaxDiameterPx = 72.0;
  static const _soilBrushDefaultDiameterPx = 30.0;
  static const _metersToFeet = 3.28084;
  static const _squareMetersToSquareFeet = 10.7639;
  static const _squareMetersToAcres = 0.000247105381;
  static const ll.Distance _distanceCalculator = ll.Distance();
  static const _defaultZoom = 22.0;

  final MapController _mapController = MapController();

  MapCamera? _camera;
  _Tool? _activeTool;
  bool _spaceHeld = false;

  final List<_CanvasFeature> _features = [];
  final List<ll.LatLng> _draftPoints = [];
  final List<ll.LatLng> _freehandBuffer = [];

  int? _trackingPointerId;
  Offset? _pointerDownPosition;
  bool _dragThresholdMet = false;
  _VertexHit? _draggingVertex;
  ll.LatLng? _dragVertexOriginalPoint;
  _TransformHandleHit? _activeTransformHandle;
  List<ll.LatLng>? _transformOriginalPoints;
  Offset? _transformCenterScreen;
  double? _transformStartDistance;
  double? _transformStartAngle;

  DateTime? _lastVertexTapAt;
  _VertexHit? _lastVertexTap;
  Offset? _lastVertexTapPosition;
  ll.LatLng? _hoverDraftPoint;
  Offset? _hoverCanvasPosition;
  DateTime _lastCameraUiUpdateAt = DateTime.fromMillisecondsSinceEpoch(0);

  String? _selectedFeatureId;
  String? _statusMessage;
  String? _defaultPlantKind;
  double _soilBrushDiameterPx = _soilBrushDefaultDiameterPx;
  bool _angleSnapEnabled = false;
  bool _vertexSnapEnabled = true;
  bool _snapOverrideHeld = false;
  bool _isPersisting = false;
  bool _showMapLayer = true;
  final List<Area> _areas = [];
  Area? _editingArea;
  final TextEditingController _layoutNameController =
      TextEditingController(text: 'Untitled Layout');

  void _updateCameraForUi({bool force = false}) {
    final nextCamera = _mapController.camera;
    _camera = nextCamera;
    if (!mounted) {
      return;
    }
    final now = DateTime.now();
    if (!force && now.difference(_lastCameraUiUpdateAt) < const Duration(milliseconds: 33)) {
      return;
    }
    _lastCameraUiUpdateAt = now;
    setState(() {
      _camera = nextCamera;
    });
  }

  MapCamera? _liveCamera() {
    try {
      return _mapController.camera;
    } catch (_) {
      return _camera;
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _moveToCurrentLocation();
    _loadAreas();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _mapController.dispose();
    _layoutNameController.dispose();
    super.dispose();
  }

  double _gridIntervalForZoom(double zoom) {
    if (zoom >= 23) {
      return 0.00000125;
    } else if (zoom >= 22) {
      return 0.0000025;
    } else if (zoom >= 20) {
      return 0.00001;
    } else if (zoom >= 18) {
      return 0.00005;
    } else if (zoom >= 16) {
      return 0.0001;
    } else if (zoom >= 14) {
      return 0.0005;
    } else if (zoom >= 12) {
      return 0.001;
    } else if (zoom >= 10) {
      return 0.005;
    } else if (zoom >= 8) {
      return 0.01;
    } else if (zoom >= 6) {
      return 0.1;
    } else {
      return 1.0;
    }
  }

  double _effectiveGridIntervalForCamera(MapCamera camera) {
    var interval = _gridIntervalForZoom(camera.zoom);
    const minPixelSpacing = 28.0;

    final center = camera.center;
    final centerScreen = camera.latLngToScreenOffset(center);
    var latSpacingPx = (camera
            .latLngToScreenOffset(ll.LatLng(center.latitude + interval, center.longitude)) -
        centerScreen)
        .distance;
    var lngSpacingPx = (camera
            .latLngToScreenOffset(ll.LatLng(center.latitude, center.longitude + interval)) -
        centerScreen)
        .distance;

    var guard = 0;
    while ((latSpacingPx < minPixelSpacing || lngSpacingPx < minPixelSpacing) && guard < 16) {
      interval *= 2;
      latSpacingPx = (camera
              .latLngToScreenOffset(ll.LatLng(center.latitude + interval, center.longitude)) -
          centerScreen)
          .distance;
      lngSpacingPx = (camera
              .latLngToScreenOffset(ll.LatLng(center.latitude, center.longitude + interval)) -
          centerScreen)
          .distance;
      guard++;
    }

    return interval;
  }

  String _formatGridSize(double latInterval) {
    // Approximate latitude degree to meters: 1 degree ≈ 111 km
    const metersPerDegreeLat = 111000.0;
    final metersPerGridSquare = latInterval * metersPerDegreeLat;
    final feetPerGridSquare = metersPerGridSquare * _metersToFeet;

    if (metersPerGridSquare >= 1000) {
      final km = metersPerGridSquare / 1000;
      return 'Grid: ${km.toStringAsFixed(1)} km';
    } else if (metersPerGridSquare >= 1) {
      return 'Grid: ${metersPerGridSquare.toStringAsFixed(0)} m';
    } else if (feetPerGridSquare >= 1) {
      return 'Grid: ${feetPerGridSquare.toStringAsFixed(0)} ft';
    } else {
      return 'Grid: ${(feetPerGridSquare * 12).toStringAsFixed(0)} in';
    }
  }

  String _randomId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final random = math.Random().nextInt(1 << 32);
    return 'layout-${now.toRadixString(16)}-${random.toRadixString(16)}';
  }

  /// Pushes the current [_features] list to [canvasStateProvider] so that
  /// [TableScreen] always reflects the latest state.
  void _syncToProvider() {
    ref.read(canvasStateProvider.notifier).setFeatures(
      _features.map((f) {
        final Color outlineColor;
        final double outlineWidth;
        if (f.geometryType == _GeometryType.polygon) {
          outlineColor = _polygonOutlineColor(f.tool);
          outlineWidth = _polygonOutlineWidth(f.tool, isSelected: false);
        } else if (f.geometryType == _GeometryType.polyline) {
          outlineColor = _polylineColor(f.tool);
          outlineWidth = 2.5;
        } else {
          outlineColor = _colorForTool(f.tool);
          outlineWidth = 0;
        }
        return CanvasFeatureSnapshot(
          id: f.id,
          toolKey: f.tool.name,
          toolLabel: _toolLabel(f.tool),
          toolIcon: _toolIcon(f.tool),
          geometryType: f.geometryType.name,
          fillColor: f.color,
          outlineColor: outlineColor,
          outlineWidth: outlineWidth,
          points: List.unmodifiable(f.points),
          properties: Map.unmodifiable(f.properties),
        );
      }).toList(),
    );
  }

  Future<void> _loadAreas() async {
    try {
      final areas = await ref.read(gardenRepositoryProvider).listAreas();
      if (!mounted) {
        return;
      }
      setState(() {
        _areas
          ..clear()
          ..addAll(areas);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage = 'Could not load saved layouts right now.';
      });
    }
  }

  Map<String, dynamic> _serializeCanvas() {
    final camera = _liveCamera();
    return {
      'schema': 'featureCanvasV1',
      'map': {
        'center': {
          'lat': (camera?.center ?? _defaultCenter).latitude,
          'lng': (camera?.center ?? _defaultCenter).longitude,
        },
        'zoom': camera?.zoom ?? 18,
      },
      if (_defaultPlantKind != null) 'defaultPlantKind': _defaultPlantKind,
      'features': _features
          .map(
            (feature) => {
              'id': feature.id,
              'tool': feature.tool.name,
              'geometryType': feature.geometryType.name,
              'color': feature.color.toARGB32(),
              'points': feature.points
                  .map(
                    (point) => {
                      'lat': point.latitude,
                      'lng': point.longitude,
                    },
                  )
                  .toList(growable: false),
              'properties': feature.properties,
            },
          )
          .toList(growable: false),
    };
  }

  bool _loadCanvasFromJson(String geometryJson) {
    try {
      final decoded = jsonDecode(geometryJson);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('invalid root');
      }
      if (decoded['schema'] != 'featureCanvasV1') {
        throw const FormatException('unsupported schema');
      }

      final featureItems = decoded['features'];
      if (featureItems is! List) {
        throw const FormatException('features missing');
      }

      final parsedFeatures = <_CanvasFeature>[];
      for (final featureItem in featureItems) {
        if (featureItem is! Map<String, dynamic>) {
          continue;
        }

        final toolName = featureItem['tool'] as String?;
        final geometryTypeName = featureItem['geometryType'] as String?;
        if (toolName == null || geometryTypeName == null) {
          continue;
        }

        final tool = _Tool.values.where((item) => item.name == toolName).firstOrNull;
        final geometryType = _GeometryType.values
            .where((item) => item.name == geometryTypeName)
            .firstOrNull;
        if (tool == null || geometryType == null) {
          continue;
        }

        final pointItems = featureItem['points'];
        if (pointItems is! List) {
          continue;
        }
        final points = <ll.LatLng>[];
        for (final pointItem in pointItems) {
          if (pointItem is! Map<String, dynamic>) {
            continue;
          }
          final lat = (pointItem['lat'] as num?)?.toDouble();
          final lng = (pointItem['lng'] as num?)?.toDouble();
          if (lat == null || lng == null) {
            continue;
          }
          points.add(ll.LatLng(lat, lng));
        }
        if (points.isEmpty) {
          continue;
        }

        final rawProperties = featureItem['properties'];
        final properties = <String, String>{};
        if (rawProperties is Map<String, dynamic>) {
          for (final entry in rawProperties.entries) {
            properties[entry.key] = '${entry.value}';
          }
        }

        parsedFeatures.add(
          _CanvasFeature(
            id: (featureItem['id'] as String?) ?? _randomId(),
            tool: tool,
            geometryType: geometryType,
            points: points,
            color: Color((featureItem['color'] as num?)?.toInt() ?? _colorForTool(tool).toARGB32()),
            properties: properties.isEmpty ? _defaultPropertiesForTool(tool) : properties,
          ),
        );
      }

      final map = decoded['map'];
      ll.LatLng? center;
      double? zoom;
      if (map is Map<String, dynamic>) {
        final centerMap = map['center'];
        if (centerMap is Map<String, dynamic>) {
          final lat = (centerMap['lat'] as num?)?.toDouble();
          final lng = (centerMap['lng'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            center = ll.LatLng(lat, lng);
          }
        }
        zoom = (map['zoom'] as num?)?.toDouble();
      }

      setState(() {
        _features
          ..clear()
          ..addAll(parsedFeatures);
        _draftPoints.clear();
        _freehandBuffer.clear();
        _selectedFeatureId = null;
        _defaultPlantKind = decoded['defaultPlantKind'] as String?;
        _statusMessage = null;
      });
      _syncToProvider();

      if (center != null) {
        _mapController.move(center, zoom ?? 18);
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveCurrentLayout() async {
    final name = _layoutNameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _statusMessage = 'Please enter a layout name before saving.';
      });
      return;
    }

    if (_features.isEmpty) {
      setState(() {
        _statusMessage = 'Draw at least one feature before saving.';
      });
      return;
    }

    setState(() {
      _isPersisting = true;
      _statusMessage = null;
    });

    try {
      final repository = ref.read(gardenRepositoryProvider);
      final geometryJson = jsonEncode(_serializeCanvas());
      final editingArea = _editingArea;
      final id = editingArea?.id ?? _randomId();
      final area = Area(
        id: id,
        lineageId: editingArea?.lineageId ?? id,
        version: editingArea?.version ?? 1,
        name: name,
        areaType: 'feature-layout',
        geometryJson: geometryJson,
      );

      if (editingArea == null) {
        await repository.createArea(area);
      } else {
        await repository.updateArea(area);
      }

      await _loadAreas();

      if (!mounted) {
        return;
      }

      setState(() {
        _editingArea = area;
        _statusMessage = 'Saved "$name".';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage = 'Save failed. Check backend status and try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isPersisting = false;
        });
      }
    }
  }

  Future<void> _openLayoutPicker() async {
    if (_areas.isEmpty) {
      await _loadAreas();
    }
    if (!mounted) {
      return;
    }

    final selected = await showModalBottomSheet<Area>(
      context: context,
      backgroundColor: const Color(0xFF11131A),
      builder: (context) {
        if (_areas.isEmpty) {
          return const SizedBox(
            height: 140,
            child: Center(
              child: Text('No saved layouts yet.', style: TextStyle(color: Colors.white70)),
            ),
          );
        }

        return SafeArea(
          child: ListView.builder(
            itemCount: _areas.length,
            itemBuilder: (context, index) {
              final area = _areas[index];
              return ListTile(
                title: Text(area.name, style: const TextStyle(color: Colors.white)),
                subtitle: Text(
                  '${area.areaType} • v${area.version}',
                  style: const TextStyle(color: Color(0xFFB6BDD0)),
                ),
                onTap: () => Navigator.of(context).pop(area),
              );
            },
          ),
        );
      },
    );

    if (!mounted || selected == null) {
      return;
    }

    final loaded = _loadCanvasFromJson(selected.geometryJson);
    setState(() {
      _editingArea = selected;
      _layoutNameController.text = selected.name;
      _statusMessage = loaded
          ? 'Loaded "${selected.name}".'
          : 'Could not load this layout. Try another saved layout.';
    });
  }

  bool _handleKeyEvent(KeyEvent event) {
    final altHeld = HardwareKeyboard.instance.isAltPressed;
    if (altHeld != _snapOverrideHeld) {
      setState(() {
        _snapOverrideHeld = altHeld;
      });
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      final held = event is KeyDownEvent || event is KeyRepeatEvent;
      if (held != _spaceHeld) {
        setState(() {
          _spaceHeld = held;
        });
      }
    }

    if (event is! KeyDownEvent) {
      return false;
    }

    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        // Force-clear any in-progress draft (including invalid polygons) then deselect
        if (_draftPoints.isNotEmpty || _freehandBuffer.isNotEmpty) {
          setState(() {
            _draftPoints.clear();
            _freehandBuffer.clear();
            _hoverDraftPoint = null;
            _statusMessage = 'Draft discarded.';
          });
        }
        _deselectTool();
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _finalizeDraft(manualClose: true);
      case LogicalKeyboardKey.delete:
      case LogicalKeyboardKey.backspace:
        _deleteSelectedFeature();
      case LogicalKeyboardKey.keyZ:
        if (HardwareKeyboard.instance.isControlPressed) {
          _undoLastDraftPoint();
        }
      case LogicalKeyboardKey.digit1:
        _switchTool(_Tool.propertyLot);
      case LogicalKeyboardKey.digit2:
        _switchTool(_Tool.building);
      case LogicalKeyboardKey.digit3:
        _switchTool(_Tool.soil);
      case LogicalKeyboardKey.digit4:
        _switchTool(_Tool.bedBox);
      case LogicalKeyboardKey.digit5:
        _switchTool(_Tool.fence);
      case LogicalKeyboardKey.digit6:
        _switchTool(_Tool.irrigation);
      case LogicalKeyboardKey.digit7:
        _switchTool(_Tool.plant);
      default:
        break;
    }
    return false;
  }

  Future<void> _moveToCurrentLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _showMapLayer = false;
            _statusMessage = 'Location unavailable. Satellite map disabled.';
          });
        }
        return;
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) {
        return;
      }
      _mapController.move(ll.LatLng(position.latitude, position.longitude), _defaultZoom);
    } catch (_) {
      // Use the default center when location is unavailable.
      if (mounted) {
        setState(() {
          _showMapLayer = false;
        });
      }
    }
  }

  Future<void> _switchTool(_Tool nextTool) async {
    if (nextTool == _activeTool) {
      await _deselectTool();
      return;
    }

    final didFinalize = await _finalizeDraft(onToolExit: true);
    if (!didFinalize || !mounted) {
      return;
    }

    setState(() {
      _activeTool = nextTool;
      _hoverDraftPoint = null;
      _statusMessage = null;
      // Auto-enable angle snap for building tool, disable for others
      _angleSnapEnabled = nextTool == _Tool.building;
    });
  }

  Future<void> _deselectTool() async {
    final didFinalize = await _finalizeDraft(onToolExit: true);
    if (!didFinalize || !mounted) {
      return;
    }
    setState(() {
      _activeTool = null;
      _hoverDraftPoint = null;
      _statusMessage = 'No tool selected. Tap a shape for properties, drag to pan.';
      // Reset angle snap to default when deselecting tool
      _angleSnapEnabled = false;
    });
  }

  Future<bool> _finalizeDraft({
    bool manualClose = false,
    bool onToolExit = false,
  }) async {
    if (_draftPoints.isEmpty) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      return true;
    }

    final activeTool = _activeTool;
    if (activeTool == null) {
      setState(() {
        _draftPoints.clear();
        _freehandBuffer.clear();
        _hoverDraftPoint = null;
      });
      return true;
    }

    final geometryType = _geometryForTool(activeTool);
    final draftPoints = List<ll.LatLng>.from(_draftPoints);

    if (geometryType == _GeometryType.polygon) {
      if (draftPoints.length < 3) {
        if (onToolExit) {
          setState(() {
            _draftPoints.clear();
            _freehandBuffer.clear();
            _hoverDraftPoint = null;
            _statusMessage = 'Discarded incomplete ${_toolLabel(activeTool).toLowerCase()} shape.';
          });
          return true;
        }

        setState(() {
          _statusMessage = 'Need at least 3 points to close this shape.';
        });
        return false;
      }

      if (_polygonSelfIntersects(draftPoints)) {
        setState(() {
          _statusMessage =
              'This polygon crosses itself. Move or delete vertices before closing it.';
        });
        return false;
      }

      if (_overlapsSameToolPolygon(activeTool, draftPoints)) {
        setState(() {
          final label = _toolLabel(activeTool).toLowerCase();
          _statusMessage = 'That $label overlaps an existing $label. Adjust it before closing.';
        });
        return false;
      }

      _commitFeature(
        tool: activeTool,
        geometryType: _GeometryType.polygon,
        points: draftPoints,
      );

      setState(() {
        _draftPoints.clear();
        _freehandBuffer.clear();
        _hoverDraftPoint = null;
        _statusMessage = manualClose || onToolExit
            ? '${_toolLabel(activeTool)} shape closed.'
            : null;
      });

      if (manualClose && !onToolExit) {
        unawaited(_deselectTool());
      }
      return true;
    }

    if (geometryType == _GeometryType.polyline) {
      if (draftPoints.length < 2) {
        if (onToolExit) {
          setState(() {
            _draftPoints.clear();
            _freehandBuffer.clear();
            _hoverDraftPoint = null;
            _statusMessage = 'Discarded incomplete ${_toolLabel(activeTool).toLowerCase()} line.';
          });
          return true;
        }

        setState(() {
          _statusMessage = 'Need at least 2 points to finish this line.';
        });
        return false;
      }

      _commitFeature(
        tool: activeTool,
        geometryType: _GeometryType.polyline,
        points: draftPoints,
      );

      setState(() {
        _draftPoints.clear();
        _freehandBuffer.clear();
        _hoverDraftPoint = null;
        _statusMessage = '${_toolLabel(activeTool)} line finished.';
      });

      if (manualClose && !onToolExit) {
        unawaited(_deselectTool());
      }
      return true;
    }

    return true;
  }

  void _commitFeature({
    required _Tool tool,
    required _GeometryType geometryType,
    required List<ll.LatLng> points,
    Map<String, String>? properties,
  }) {
    final feature = _CanvasFeature(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_features.length}',
      tool: tool,
      geometryType: geometryType,
      points: List<ll.LatLng>.from(points),
      color: _colorForTool(tool),
      properties: properties ?? _defaultPropertiesForTool(tool),
    );

    setState(() {
      _features.add(feature);
      _selectedFeatureId = feature.id;
    });
    _syncToProvider();
  }

  Future<void> _placePlantAt(Offset position) async {
    final point = _latLngFromInput(position);
    if (point == null) {
      return;
    }

    final plantKind = _defaultPlantKind ?? await _showPlantKindDialog();
    if (!mounted || plantKind == null || plantKind.trim().isEmpty) {
      return;
    }

    final feature = _CanvasFeature(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_features.length}',
      tool: _Tool.plant,
      geometryType: _GeometryType.point,
      points: [point],
      color: _colorForTool(_Tool.plant),
      properties: {
        'name': plantKind,
        'plantKind': plantKind,
      },
    );

    setState(() {
      _defaultPlantKind = plantKind;
      _features.add(feature);
      _selectedFeatureId = feature.id;
      _statusMessage = 'Plant set to $plantKind.';
    });
    _syncToProvider();
  }

  Future<void> _capturePlantAtCurrentLocation() async {
    if (kIsWeb) {
      return;
    }

    final plantKind = _defaultPlantKind ?? await _showPlantKindDialog();
    if (!mounted || plantKind == null || plantKind.trim().isEmpty) {
      return;
    }

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) {
          return;
        }
        setState(() {
          _statusMessage = 'Location services are off. Enable GPS and try again.';
        });
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) {
          return;
        }
        setState(() {
          _statusMessage = 'Location permission denied. Cannot place plant from GPS.';
        });
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 12),
        ),
      );

      final image = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 92,
      );

      if (!mounted) {
        return;
      }
      if (image == null) {
        setState(() {
          _statusMessage = 'Plant capture cancelled before taking photo.';
        });
        return;
      }

      final point = ll.LatLng(position.latitude, position.longitude);
      final feature = _CanvasFeature(
        id: '${DateTime.now().microsecondsSinceEpoch}-${_features.length}',
        tool: _Tool.plant,
        geometryType: _GeometryType.point,
        points: [point],
        color: _colorForTool(_Tool.plant),
        properties: {
          'name': plantKind,
          'plantKind': plantKind,
          'photoPath': image.path,
          'capturedAt': DateTime.now().toIso8601String(),
          'gpsAccuracyM': position.accuracy.toStringAsFixed(2),
          'latitude': position.latitude.toStringAsFixed(8),
          'longitude': position.longitude.toStringAsFixed(8),
        },
      );

      setState(() {
        _defaultPlantKind = plantKind;
        _features.add(feature);
        _selectedFeatureId = feature.id;
        _statusMessage = position.accuracy <= 0.5
            ? 'Plant captured with photo and high-accuracy GPS.'
            : 'Plant captured (GPS accuracy ±${position.accuracy.toStringAsFixed(1)} m).';
      });
      _syncToProvider();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage = 'Unable to capture plant from GPS/camera right now.';
      });
    }
  }

  void _clearDraft() {
    setState(() {
      _draftPoints.clear();
      _freehandBuffer.clear();
      _hoverDraftPoint = null;
      _statusMessage = 'Draft cleared.';
    });
  }

  void _undoLastDraftPoint() {
    if (_draftPoints.isEmpty) {
      return;
    }
    setState(() {
      _draftPoints.removeLast();
      _statusMessage = null;
    });
  }

  void _deleteSelectedFeature() {
    final selectedFeatureId = _selectedFeatureId;
    if (selectedFeatureId == null) {
      return;
    }

    setState(() {
      _features.removeWhere((feature) => feature.id == selectedFeatureId);
      _selectedFeatureId = null;
      _statusMessage = 'Feature deleted.';
    });
    _syncToProvider();
  }

  ll.LatLng? _toLatLng(Offset localPosition) {
    final camera = _liveCamera();
    if (camera == null) {
      return null;
    }
    return camera.screenOffsetToLatLng(localPosition);
  }

  ll.LatLng? _latLngFromInput(Offset localPosition, {_VertexHit? excludeVertex}) {
    final base = _toLatLng(localPosition);
    if (base == null) {
      return null;
    }
    final snapped = _nearestSnapVertex(localPosition, excludeVertex: excludeVertex);
    return snapped ?? base;
  }

  ll.LatLng? _nearestSnapVertex(Offset localPosition, {_VertexHit? excludeVertex}) {
    if (!_vertexSnapEnabled || _snapOverrideHeld) {
      return null;
    }

    ll.LatLng? winner;
    var bestDistance = _vertexSnapRadius;

    for (var index = 0; index < _draftPoints.length; index++) {
      if (excludeVertex != null && excludeVertex.isDraft && excludeVertex.vertexIndex == index) {
        continue;
      }
      final screen = _toScreen(_draftPoints[index]);
      if (screen == null) {
        continue;
      }
      final distance = (screen - localPosition).distance;
      if (distance <= bestDistance) {
        bestDistance = distance;
        winner = _draftPoints[index];
      }
    }

    for (final feature in _features) {
      for (var index = 0; index < feature.points.length; index++) {
        if (excludeVertex != null &&
            !excludeVertex.isDraft &&
            excludeVertex.featureId == feature.id &&
            excludeVertex.vertexIndex == index) {
          continue;
        }
        final screen = _toScreen(feature.points[index]);
        if (screen == null) {
          continue;
        }
        final distance = (screen - localPosition).distance;
        if (distance <= bestDistance) {
          bestDistance = distance;
          winner = feature.points[index];
        }
      }
    }

    return winner;
  }

  ll.LatLng _applyAngleSnapToDraftPoint(ll.LatLng candidatePoint) {
    if (!_angleSnapEnabled || _snapOverrideHeld || _draftPoints.length < 2) {
      return candidatePoint;
    }

    final anchor = _toScreen(_draftPoints.last);
    final previous = _toScreen(_draftPoints[_draftPoints.length - 2]);
    final candidate = _toScreen(candidatePoint);
    if (anchor == null || previous == null || candidate == null) {
      return candidatePoint;
    }

    final baseVector = anchor - previous;
    if (baseVector.distance == 0) {
      return candidatePoint;
    }

    final candidateVector = candidate - anchor;
    if (candidateVector.distance == 0) {
      return candidatePoint;
    }

    final baseAngle = math.atan2(baseVector.dy, baseVector.dx);
    final candidateAngle = math.atan2(candidateVector.dy, candidateVector.dx);
    final delta = _normalizeAngle(candidateAngle - baseAngle);
    final snappedDelta = (delta / _angleSnapStep).round() * _angleSnapStep;
    final snappedAngle = baseAngle + snappedDelta;
    final snappedScreen = Offset(
      anchor.dx + math.cos(snappedAngle) * candidateVector.distance,
      anchor.dy + math.sin(snappedAngle) * candidateVector.distance,
    );

    return _toLatLng(snappedScreen) ?? candidatePoint;
  }

  double _normalizeAngle(double angle) {
    var output = angle;
    while (output > math.pi) {
      output -= 2 * math.pi;
    }
    while (output < -math.pi) {
      output += 2 * math.pi;
    }
    return output;
  }

  Offset? _toScreen(ll.LatLng point) {
    final camera = _liveCamera();
    if (camera == null) {
      return null;
    }
    return camera.latLngToScreenOffset(point);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_spaceHeld || _trackingPointerId != null) {
      return;
    }

    if (_activeTool == null) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      _trackingPointerId = event.pointer;
      _pointerDownPosition = event.localPosition;
      _dragThresholdMet = false;
      return;
    }

    if (_activeTool == _Tool.soil) {
      _trackingPointerId = event.pointer;
      _pointerDownPosition = event.localPosition;
      _dragThresholdMet = false;
      _freehandBuffer.clear();
      _draggingVertex = null;
      _dragVertexOriginalPoint = null;
      return;
    }

    final transformHit = _transformHandleHitAt(event.localPosition);
    if (transformHit != null) {
      final feature = _featureById(transformHit.featureId);
      if (feature == null) {
        return;
      }
      final center = _centroidScreen(feature.points);
      if (center == null) {
        return;
      }
      _trackingPointerId = event.pointer;
      _pointerDownPosition = event.localPosition;
      _dragThresholdMet = false;
      _activeTransformHandle = transformHit;
      _transformOriginalPoints = List<ll.LatLng>.from(feature.points);
      _transformCenterScreen = center;
      _transformStartDistance = (event.localPosition - center).distance;
      _transformStartAngle = math.atan2(
        event.localPosition.dy - center.dy,
        event.localPosition.dx - center.dx,
      );
      setState(() {
        _selectedFeatureId = feature.id;
        _statusMessage = null;
      });
      return;
    }

    final vertexHit = _vertexHitAt(event.localPosition);

    _trackingPointerId = event.pointer;
    _pointerDownPosition = event.localPosition;
    _dragThresholdMet = false;
    _freehandBuffer.clear();
    _draggingVertex = vertexHit;
    _dragVertexOriginalPoint = vertexHit == null ? null : _pointForVertexHit(vertexHit);

    if (vertexHit != null) {
      setState(() {
        _selectedFeatureId = vertexHit.featureId;
        _statusMessage = null;
      });
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _trackingPointerId) {
      return;
    }

    final pointerDownPosition = _pointerDownPosition;
    if (pointerDownPosition == null) {
      return;
    }

    if (!_dragThresholdMet &&
        (event.localPosition - pointerDownPosition).distance > _dragThreshold) {
      _dragThresholdMet = true;
    }

    final activeTransformHandle = _activeTransformHandle;
    if (activeTransformHandle != null) {
      _applyTransformHandle(activeTransformHandle, event.localPosition);
      return;
    }

    final draggingVertex = _draggingVertex;
    if (draggingVertex != null) {
      final nextPoint = _latLngFromInput(
        event.localPosition,
        excludeVertex: draggingVertex,
      );
      if (nextPoint == null) {
        return;
      }
      _updateVertexHit(draggingVertex, nextPoint);
      return;
    }

    if (!_toolSupportsFreehand(_activeTool)) {
      return;
    }

    if (_dragThresholdMet && _freehandBuffer.isEmpty) {
      final seed = _toLatLng(pointerDownPosition);
      if (seed != null) {
        setState(() {
          _freehandBuffer.add(seed);
        });
      }
    }

    if (_dragThresholdMet) {
      final nextPoint = _toLatLng(event.localPosition);
      if (nextPoint != null) {
        final shouldAppend = () {
          if (_activeTool != _Tool.soil || _freehandBuffer.isEmpty) {
            return true;
          }
          final previousScreen = _toScreen(_freehandBuffer.last);
          final nextScreen = _toScreen(nextPoint);
          if (previousScreen == null || nextScreen == null) {
            return true;
          }
          final minSpacing = (_soilBrushDiameterPx * 0.45).clamp(6.0, 24.0);
          return (nextScreen - previousScreen).distance >= minSpacing;
        }();

        if (shouldAppend) {
          setState(() {
            _freehandBuffer.add(nextPoint);
          });
        }
      }
    }
  }

  void _onPointerHover(PointerHoverEvent event) {
    if (!mounted) {
      return;
    }
    final previous = _hoverCanvasPosition;
    if (_activeTool == _Tool.soil &&
        previous != null &&
        (event.localPosition - previous).distance < 1.5) {
      return;
    }
    setState(() {
      _hoverCanvasPosition = event.localPosition;
    });
    _updateHoverDraftPoint(event.localPosition);
  }

  void _clearHoverState() {
    if ((_hoverDraftPoint == null && _hoverCanvasPosition == null) || !mounted) {
      return;
    }
    setState(() {
      _hoverDraftPoint = null;
      _hoverCanvasPosition = null;
    });
  }

  void _updateHoverDraftPoint(Offset localPosition) {
    if (!mounted) {
      return;
    }

    final activeTool = _activeTool;
    if (activeTool == null || _trackingPointerId != null || _draftPoints.isEmpty) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      return;
    }

    if (activeTool == _Tool.soil) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      return;
    }

    final geometry = _geometryForTool(activeTool);
    if (geometry != _GeometryType.polygon && geometry != _GeometryType.polyline) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      return;
    }

    final raw = _latLngFromInput(localPosition);
    final candidate = raw == null ? null : _applyAngleSnapToDraftPoint(raw);

    if (candidate == null) {
      if (_hoverDraftPoint != null) {
        setState(() {
          _hoverDraftPoint = null;
        });
      }
      return;
    }

    setState(() {
      _hoverDraftPoint = candidate;
    });
  }

  MouseCursor get _canvasCursor {
    if (_trackingPointerId != null &&
        _dragThresholdMet &&
        _activeTransformHandle == null &&
        _draggingVertex == null &&
        _activeTool == null) {
      return SystemMouseCursors.grabbing;
    }

    if (_activeTool == _Tool.soil) {
      return SystemMouseCursors.precise;
    }

    final hoverPosition = _hoverCanvasPosition;
    if (hoverPosition != null) {
      if (_transformHandleHitAt(hoverPosition) != null || _vertexHitAt(hoverPosition) != null) {
        return SystemMouseCursors.click;
      }
      if (_activeTool == null && _featureHitAt(hoverPosition) != null) {
        return SystemMouseCursors.click;
      }
    }

    if (_activeTool == null) {
      return SystemMouseCursors.grab;
    }

    return SystemMouseCursors.precise;
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _trackingPointerId) {
      return;
    }

    final draggingVertex = _draggingVertex;
    final pointerDownPosition = _pointerDownPosition;
    final didDrag = _dragThresholdMet;

    _trackingPointerId = null;
    _pointerDownPosition = null;
    _dragThresholdMet = false;
    _draggingVertex = null;

    final activeTransformHandle = _activeTransformHandle;
    _activeTransformHandle = null;
    _transformOriginalPoints = null;
    _transformCenterScreen = null;
    _transformStartDistance = null;
    _transformStartAngle = null;

    if (activeTransformHandle != null) {
      setState(() {
        _statusMessage = activeTransformHandle.type == _TransformHandleType.rotate
            ? 'Feature rotated.'
            : 'Feature resized.';
      });
      return;
    }

    if (draggingVertex != null) {
      if (!didDrag) {
        if (draggingVertex.isDraft &&
            _geometryForTool(_activeTool) == _GeometryType.polygon &&
            _draftPoints.length >= 3) {
          _finalizeDraft(manualClose: true);
        } else {
          _handleVertexTap(draggingVertex, event.localPosition);
        }
      } else {
        _validateMovedVertex(draggingVertex);
      }
      _dragVertexOriginalPoint = null;
      return;
    }

    if (pointerDownPosition == null) {
      return;
    }

    if (_activeTool == null) {
      if (!didDrag && _draftPoints.isEmpty) {
        final featureHit = _featureHitAt(event.localPosition);
        if (featureHit != null) {
          _selectFeature(featureHit.featureId);
          _openFeatureEditor(featureHit.featureId);
        }
      }
      return;
    }

    if (didDrag && _toolSupportsFreehand(_activeTool)) {
      _commitFreehandStroke();
      return;
    }

    _handleToolTap(event.localPosition);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _trackingPointerId) {
      return;
    }

    if (_draggingVertex != null && _dragVertexOriginalPoint != null) {
      _updateVertexHit(_draggingVertex!, _dragVertexOriginalPoint!);
    }

    _trackingPointerId = null;
    _pointerDownPosition = null;
    _dragThresholdMet = false;
    _draggingVertex = null;
    _activeTransformHandle = null;
    _transformOriginalPoints = null;
    _transformCenterScreen = null;
    _transformStartDistance = null;
    _transformStartAngle = null;
    _dragVertexOriginalPoint = null;

    if (_freehandBuffer.isNotEmpty) {
      setState(() {
        _freehandBuffer.clear();
      });
    }
  }

  void _handleVertexTap(_VertexHit hit, Offset position) {
    final lastVertexTapAt = _lastVertexTapAt;
    final lastVertexTap = _lastVertexTap;
    final lastVertexTapPosition = _lastVertexTapPosition;

    final isDoubleTap = lastVertexTapAt != null &&
        lastVertexTap != null &&
        lastVertexTap.featureId == hit.featureId &&
        lastVertexTap.vertexIndex == hit.vertexIndex &&
        lastVertexTap.isDraft == hit.isDraft &&
        DateTime.now().difference(lastVertexTapAt) <= _doubleTapWindow &&
        lastVertexTapPosition != null &&
        (lastVertexTapPosition - position).distance <= _doubleTapDistance;

    if (isDoubleTap) {
      _deleteVertex(hit);
      _lastVertexTapAt = null;
      _lastVertexTap = null;
      _lastVertexTapPosition = null;
      return;
    }

    _lastVertexTapAt = DateTime.now();
    _lastVertexTap = hit;
    _lastVertexTapPosition = position;
  }

  void _handleToolTap(Offset position) {
    if (_activeTool == _Tool.soil) {
      setState(() {
        _statusMessage = 'Drag to paint soil. Click is disabled for brush mode.';
      });
      return;
    }

    switch (_geometryForTool(_activeTool)) {
      case _GeometryType.polygon:
        _handlePolygonTap(position);
      case _GeometryType.polyline:
        _handlePolylineTap(position);
      case _GeometryType.point:
        _placePlantAt(position);
      case _GeometryType.none:
        break;
    }
  }

  void _handlePolygonTap(Offset position) {
    final rawPoint = _latLngFromInput(position);
    if (rawPoint == null) {
      return;
    }

    final point = _applyAngleSnapToDraftPoint(rawPoint);

    if (_draftPoints.length >= 3) {
      for (final vertex in _draftPoints) {
        final vertexScreen = _toScreen(vertex);
        final candidateScreen = _toScreen(point);
        if (vertexScreen != null &&
            candidateScreen != null &&
            (vertexScreen - candidateScreen).distance <= _vertexHitRadius) {
          unawaited(_finalizeDraft(manualClose: true));
          return;
        }
      }
    }

    if (_wouldCrossWhenAppending(_draftPoints, point)) {
      setState(() {
        _statusMessage = 'That segment would cross the polygon. Point ignored.';
          if (_sameTypePolygonExistsAt(position)) {
            setState(() {
              _statusMessage = 'Cannot nest a ${_toolLabel(_activeTool!).toLowerCase()} inside another ${_toolLabel(_activeTool!).toLowerCase()}. Try a different tool type.';
            });
            return;
          }

      });
      return;
    }

    setState(() {
      _draftPoints.add(point);
      _statusMessage = null;
    });
  }

  void _handlePolylineTap(Offset position) {
        if (_sameTypePolylineExistsAt(position)) {
          setState(() {
            _statusMessage = 'Cannot nest a ${_toolLabel(_activeTool!).toLowerCase()} inside another ${_toolLabel(_activeTool!).toLowerCase()}. Try a different tool type.';
          });
          return;
        }

    final rawPoint = _latLngFromInput(position);
    if (rawPoint == null) {
      return;
    }

    final point = _applyAngleSnapToDraftPoint(rawPoint);

    setState(() {
      _draftPoints.add(point);
      _statusMessage = null;
    });
  }

  void _commitFreehandStroke() {
    if (_freehandBuffer.length < 2) {
      setState(() {
        _freehandBuffer.clear();
      });
      return;
    }

    if (_activeTool == _Tool.soil) {
      final sampled = _sampleSoilStrokePoints(_freehandBuffer);
      if (sampled.length < 2) {
        setState(() {
          _freehandBuffer.clear();
          _statusMessage = 'Brush stroke was too short.';
        });
        return;
      }

      setState(() {
        final boundsProps = _soilStrokeBoundsProperties(sampled);
        _features.add(
          _CanvasFeature(
            id: '${DateTime.now().microsecondsSinceEpoch}-${_features.length}',
            tool: _Tool.soil,
            geometryType: _GeometryType.polyline,
            points: sampled,
            color: _colorForTool(_Tool.soil),
            properties: {
              ..._defaultPropertiesForTool(_Tool.soil),
              'soilBrushStroke': '1',
              'brushDiameterPx': _soilBrushDiameterPx.toStringAsFixed(0),
              ...boundsProps,
            },
          ),
        );
        _selectedFeatureId = _features.last.id;
        _freehandBuffer.clear();
        _statusMessage = 'Soil area painted.';
      });
      _syncToProvider();
      return;
    }

    final epsilon = _freehandSimplificationEpsilon(_freehandBuffer);

    final simplified = _rdpSimplify(
      _freehandBuffer,
      epsilon,
    );

    setState(() {
      _draftPoints.addAll(simplified);
      _freehandBuffer.clear();
      _statusMessage = null;
    });
  }

  double _freehandSimplificationEpsilon(List<ll.LatLng> points) {
    if (points.length < 3) {
      return 0.0;
    }

    // Keep short, curvy strokes much more faithful while simplifying large strokes harder.

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    var totalLengthMeters = 0.0;

    for (var index = 1; index < points.length; index++) {
      final point = points[index];
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
      totalLengthMeters += _distanceCalculator.as(
        ll.LengthUnit.Meter,
        points[index - 1],
        point,
      );
    }

    final diagonalMeters = _distanceCalculator.as(
      ll.LengthUnit.Meter,
      ll.LatLng(minLat, minLng),
      ll.LatLng(maxLat, maxLng),
    );
    final strokeScaleMeters = math.max(diagonalMeters, totalLengthMeters * 0.35);

    final sizeFactor = switch (strokeScaleMeters) {
      < 2.0 => 0.03,
      < 5.0 => 0.05,
      < 10.0 => 0.08,
      < 25.0 => 0.14,
      < 60.0 => 0.24,
      < 150.0 => 0.42,
      _ => 0.72,
    };

    const baseEpsilon = 0.000012;
    return baseEpsilon * sizeFactor;
  }

  _VertexHit? _vertexHitAt(Offset position) {
    if (_draftPoints.isNotEmpty) {
      for (var index = _draftPoints.length - 1; index >= 0; index--) {
        final screenPoint = _toScreen(_draftPoints[index]);
        if (screenPoint != null && (screenPoint - position).distance <= _vertexHitRadius) {
          return _VertexHit(featureId: null, vertexIndex: index, isDraft: true);
        }
      }
    }

    for (final feature in _features.reversed) {
      if (_isSoilBrushStroke(feature)) {
        continue;
      }
      if (feature.geometryType == _GeometryType.point) {
        continue;
      }
      for (var index = feature.points.length - 1; index >= 0; index--) {
        final screenPoint = _toScreen(feature.points[index]);
        if (screenPoint != null && (screenPoint - position).distance <= _vertexHitRadius) {
          return _VertexHit(
            featureId: feature.id,
            vertexIndex: index,
            isDraft: false,
          );
        }
      }
    }

    return null;
  }

  _FeatureHit? _featureHitAt(Offset position) {
    for (final feature in _features.reversed) {
      if (_isSoilBrushStroke(feature)) {
        continue;
      }
      if (_featureContainsPosition(feature, position)) {
        return _FeatureHit(featureId: feature.id);
      }
    }
    return null;
  }

  bool _sameTypePolygonExistsAt(Offset position) {
    final activeTool = _activeTool;
    if (activeTool == null) {
      return false;
    }

    for (final feature in _features) {
      if (feature.tool == activeTool &&
          feature.geometryType == _GeometryType.polygon &&
          _featureContainsPosition(feature, position)) {
        return true;
      }
    }
    return false;
  }

  bool _sameTypePolylineExistsAt(Offset position) {
    final activeTool = _activeTool;
    if (activeTool == null) {
      return false;
    }

    for (final feature in _features) {
      if (feature.tool == activeTool &&
          feature.geometryType == _GeometryType.polyline &&
          _featureContainsPosition(feature, position)) {
        return true;
      }
    }
    return false;
  }

  _TransformHandleHit? _transformHandleHitAt(Offset position) {
    final selectedFeatureId = _selectedFeatureId;
    if (selectedFeatureId == null) {
      return null;
    }
    final feature = _featureById(selectedFeatureId);
    if (feature == null ||
        feature.geometryType != _GeometryType.polygon ||
        !(feature.tool == _Tool.building || feature.tool == _Tool.bedBox)) {
      return null;
    }

    final handles = _transformHandlesForFeature(feature);
    final scaleHandle = handles.$1;
    final rotateHandle = handles.$2;
    if (scaleHandle != null && (scaleHandle - position).distance <= 16) {
      return _TransformHandleHit(featureId: feature.id, type: _TransformHandleType.scale);
    }
    if (rotateHandle != null && (rotateHandle - position).distance <= 16) {
      return _TransformHandleHit(featureId: feature.id, type: _TransformHandleType.rotate);
    }
    return null;
  }

  (Offset?, Offset?) _transformHandlesForFeature(_CanvasFeature feature) {
    final center = _centroidScreen(feature.points);
    if (center == null) {
      return (null, null);
    }

    final screenPoints = feature.points.map(_toScreen).whereType<Offset>().toList(growable: false);
    if (screenPoints.isEmpty) {
      return (null, null);
    }

    var maxDistance = 0.0;
    for (final point in screenPoints) {
      maxDistance = math.max(maxDistance, (point - center).distance);
    }
    final radius = math.max(36.0, maxDistance + 20.0);

    final scaleHandle = Offset(center.dx + radius, center.dy);
    final rotateHandle = Offset(center.dx, center.dy - radius);
    return (scaleHandle, rotateHandle);
  }

  Offset? _centroidScreen(List<ll.LatLng> points) {
    if (points.isEmpty) {
      return null;
    }
    var sumX = 0.0;
    var sumY = 0.0;
    var count = 0;
    for (final point in points) {
      final screen = _toScreen(point);
      if (screen == null) {
        continue;
      }
      sumX += screen.dx;
      sumY += screen.dy;
      count += 1;
    }
    if (count == 0) {
      return null;
    }
    return Offset(sumX / count, sumY / count);
  }

  void _applyTransformHandle(_TransformHandleHit hit, Offset currentPosition) {
    final feature = _featureById(hit.featureId);
    final originalPoints = _transformOriginalPoints;
    final center = _transformCenterScreen;
    final startDistance = _transformStartDistance;
    final startAngle = _transformStartAngle;
    if (feature == null ||
        originalPoints == null ||
        center == null ||
        startDistance == null ||
        startAngle == null) {
      return;
    }

    final transformedScreenPoints = <Offset>[];
    if (hit.type == _TransformHandleType.scale) {
      final currentDistance = (currentPosition - center).distance;
      final factor = (currentDistance / math.max(startDistance, 1)).clamp(0.2, 8.0);
      for (final point in originalPoints) {
        final screen = _toScreen(point);
        if (screen == null) {
          return;
        }
        transformedScreenPoints.add(center + (screen - center) * factor);
      }
    } else {
      final currentAngle = math.atan2(
        currentPosition.dy - center.dy,
        currentPosition.dx - center.dx,
      );
      final angleDelta = currentAngle - startAngle;
      final cosTheta = math.cos(angleDelta);
      final sinTheta = math.sin(angleDelta);
      for (final point in originalPoints) {
        final screen = _toScreen(point);
        if (screen == null) {
          return;
        }
        final delta = screen - center;
        transformedScreenPoints.add(
          Offset(
            center.dx + delta.dx * cosTheta - delta.dy * sinTheta,
            center.dy + delta.dx * sinTheta + delta.dy * cosTheta,
          ),
        );
      }
    }

    final transformedWorldPoints = <ll.LatLng>[];
    for (final screenPoint in transformedScreenPoints) {
      final world = _toLatLng(screenPoint);
      if (world == null) {
        return;
      }
      transformedWorldPoints.add(world);
    }

    if (feature.geometryType == _GeometryType.polygon &&
        transformedWorldPoints.length >= 3 &&
        _polygonSelfIntersects(transformedWorldPoints)) {
      return;
    }

    _replaceFeature(feature.copyWith(points: transformedWorldPoints));
  }

  bool _featureContainsPosition(_CanvasFeature feature, Offset position) {
    if (_isSoilBrushStroke(feature)) {
      return false;
    }
    switch (feature.geometryType) {
      case _GeometryType.point:
        final screen = _toScreen(feature.points.first);
        return screen != null && (screen - position).distance <= _featureHitRadius * 1.2;
      case _GeometryType.polyline:
        return _polylineHit(feature.points, position);
      case _GeometryType.polygon:
        return _polygonHit(feature.points, position);
      case _GeometryType.none:
        return false;
    }
  }

  bool _polylineHit(List<ll.LatLng> points, Offset position) {
    final screenPoints = points.map(_toScreen).whereType<Offset>().toList(growable: false);
    if (screenPoints.length < 2) {
      return false;
    }

    for (var index = 0; index < screenPoints.length - 1; index++) {
      if (_distanceToSegment(position, screenPoints[index], screenPoints[index + 1]) <= _featureHitRadius) {
        return true;
      }
    }
    return false;
  }

  bool _polygonHit(List<ll.LatLng> points, Offset position) {
    final screenPoints = points.map(_toScreen).whereType<Offset>().toList(growable: false);
    if (screenPoints.length < 3) {
      return false;
    }

    if (_pointInPolygon(position, screenPoints)) {
      return true;
    }

    for (var index = 0; index < screenPoints.length; index++) {
      final nextIndex = (index + 1) % screenPoints.length;
      if (_distanceToSegment(position, screenPoints[index], screenPoints[nextIndex]) <= _featureHitRadius) {
        return true;
      }
    }
    return false;
  }

  double _distanceToSegment(Offset point, Offset start, Offset end) {
    final delta = end - start;
    final lengthSquared = delta.dx * delta.dx + delta.dy * delta.dy;
    if (lengthSquared == 0) {
      return (point - start).distance;
    }
    final t = (((point.dx - start.dx) * delta.dx) + ((point.dy - start.dy) * delta.dy)) /
        lengthSquared;
    final clampedT = t.clamp(0.0, 1.0);
    final projection = Offset(
      start.dx + delta.dx * clampedT,
      start.dy + delta.dy * clampedT,
    );
    return (point - projection).distance;
  }

  bool _pointInPolygon(Offset point, List<Offset> polygon) {
    var inside = false;
    for (var index = 0, previous = polygon.length - 1; index < polygon.length; previous = index++) {
      final current = polygon[index];
      final prior = polygon[previous];
      final intersects = ((current.dy > point.dy) != (prior.dy > point.dy)) &&
          (point.dx <
              (prior.dx - current.dx) * (point.dy - current.dy) / (prior.dy - current.dy) +
                  current.dx);
      if (intersects) {
        inside = !inside;
      }
    }
    return inside;
  }

  ll.LatLng? _pointForVertexHit(_VertexHit hit) {
    if (hit.isDraft) {
      return _draftPoints[hit.vertexIndex];
    }
    return _featureById(hit.featureId!)?.points[hit.vertexIndex];
  }

  void _updateVertexHit(_VertexHit hit, ll.LatLng point) {
    if (hit.isDraft) {
      setState(() {
        _draftPoints[hit.vertexIndex] = point;
      });
      return;
    }

    final feature = _featureById(hit.featureId!);
    if (feature == null) {
      return;
    }

    final updatedPoints = List<ll.LatLng>.from(feature.points);
    updatedPoints[hit.vertexIndex] = point;
    _replaceFeature(feature.copyWith(points: updatedPoints));
  }

  void _validateMovedVertex(_VertexHit hit) {
    if (hit.isDraft) {
      if (_geometryForTool(_activeTool) == _GeometryType.polygon &&
          _draftPoints.length >= 3 &&
          _polygonSelfIntersects(_draftPoints)) {
        final originalPoint = _dragVertexOriginalPoint;
        if (originalPoint != null) {
          _updateVertexHit(hit, originalPoint);
        }
        setState(() {
          _statusMessage = 'That move would create a self-intersecting polygon.';
        });
      }
      return;
    }

    final feature = _featureById(hit.featureId!);
    if (feature == null) {
      return;
    }

    if (feature.geometryType == _GeometryType.polygon &&
        feature.points.length >= 3 &&
        _polygonSelfIntersects(feature.points)) {
      final originalPoint = _dragVertexOriginalPoint;
      if (originalPoint != null) {
        _updateVertexHit(hit, originalPoint);
      }
      setState(() {
        _statusMessage = 'That move would create a self-intersecting polygon.';
      });
      return;
    }

    setState(() {
      _selectedFeatureId = feature.id;
      _statusMessage = 'Vertex moved.';
    });
  }

  void _deleteVertex(_VertexHit hit) {
    if (hit.isDraft) {
      if (_draftPoints.isEmpty) {
        return;
      }
      setState(() {
        _draftPoints.removeAt(hit.vertexIndex);
        _statusMessage = 'Draft vertex deleted.';
      });
      return;
    }

    final feature = _featureById(hit.featureId!);
    if (feature == null) {
      return;
    }

    final minimumPoints = switch (feature.geometryType) {
      _GeometryType.polygon => 3,
      _GeometryType.polyline => 2,
      _GeometryType.point => 1,
      _GeometryType.none => 0,
    };

    if (feature.points.length <= minimumPoints) {
      setState(() {
        _statusMessage = 'Cannot delete more vertices from this ${_toolLabel(feature.tool).toLowerCase()} feature.';
      });
      return;
    }

    final updatedPoints = List<ll.LatLng>.from(feature.points)..removeAt(hit.vertexIndex);
    if (feature.geometryType == _GeometryType.polygon && _polygonSelfIntersects(updatedPoints)) {
      setState(() {
        _statusMessage = 'Deleting that vertex would invalidate the polygon.';
      });
      return;
    }

    _replaceFeature(feature.copyWith(points: updatedPoints));
    setState(() {
      _selectedFeatureId = feature.id;
      _statusMessage = 'Vertex deleted.';
    });
  }

  void _selectFeature(String featureId) {
    setState(() {
      _selectedFeatureId = featureId;
      _statusMessage = null;
    });
  }

  Future<void> _openFeatureEditor(String featureId) async {
    final feature = _featureById(featureId);
    if (feature == null || !mounted) {
      return;
    }

    final properties = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF11131A),
      builder: (context) => _FeatureEditorSheet(
        feature: feature,
        toolLabel: _toolLabel(feature.tool),
      ),
    );

    if (!mounted || properties == null) {
      return;
    }

    final currentFeature = _featureById(featureId);
    if (currentFeature == null) {
      return;
    }

    if (currentFeature.tool == _Tool.plant) {
      final nextPlantKind = properties['plantKind'];
      if (nextPlantKind != null && nextPlantKind.isNotEmpty) {
        _defaultPlantKind = nextPlantKind;
      }
    }

    _replaceFeature(currentFeature.copyWith(properties: properties));
    setState(() {
      _selectedFeatureId = featureId;
      _statusMessage = 'Updated ${_toolLabel(currentFeature.tool).toLowerCase()} properties.';
    });
  }

  Future<String?> _showPlantKindDialog() async {
    final controller = TextEditingController(text: _defaultPlantKind ?? 'Tomato');
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF171A22),
          title: const Text('Plant Kind', style: TextStyle(color: Colors.white)),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'What plant is this?',
              labelStyle: TextStyle(color: Color(0xFFB9BED1)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              child: const Text('Use Plant'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }

  _CanvasFeature? _featureById(String featureId) {
    for (final feature in _features) {
      if (feature.id == featureId) {
        return feature;
      }
    }
    return null;
  }

  void _replaceFeature(_CanvasFeature feature) {
    final index = _features.indexWhere((item) => item.id == feature.id);
    if (index == -1) {
      return;
    }
    setState(() {
      _features[index] = feature;
    });
    _syncToProvider();
  }

  bool _polygonSelfIntersects(List<ll.LatLng> points) {
    if (points.length < 4) {
      return false;
    }

    for (var first = 0; first < points.length; first++) {
      final firstNext = (first + 1) % points.length;
      for (var second = first + 1; second < points.length; second++) {
        final secondNext = (second + 1) % points.length;

        if (first == second ||
            firstNext == second ||
            secondNext == first ||
            first == secondNext) {
          continue;
        }

        if (_segmentsIntersect(
          points[first],
          points[firstNext],
          points[second],
          points[secondNext],
        )) {
          return true;
        }
      }
    }

    return false;
  }

  bool _overlapsSameToolPolygon(_Tool tool, List<ll.LatLng> candidate) {
    for (final feature in _features) {
      if (feature.tool != tool || feature.geometryType != _GeometryType.polygon) {
        continue;
      }
      if (_polygonsOverlap(candidate, feature.points)) {
        return true;
      }
    }
    return false;
  }

  bool _polygonsOverlap(List<ll.LatLng> a, List<ll.LatLng> b) {
    if (a.length < 3 || b.length < 3) {
      return false;
    }

    for (var ai = 0; ai < a.length; ai++) {
      final aj = (ai + 1) % a.length;
      for (var bi = 0; bi < b.length; bi++) {
        final bj = (bi + 1) % b.length;
        if (_segmentsIntersectInclusive(a[ai], a[aj], b[bi], b[bj])) {
          return true;
        }
      }
    }

    if (_pointInPolygonWorld(a.first, b) || _pointInPolygonWorld(b.first, a)) {
      return true;
    }

    return false;
  }

  bool _wouldCrossWhenAppending(List<ll.LatLng> points, ll.LatLng candidate) {
    if (points.length < 2) {
      return false;
    }

    final last = points.last;
    for (var index = 0; index < points.length - 1; index++) {
      final segmentStart = points[index];
      final segmentEnd = points[index + 1];
      if (index == points.length - 2) {
        continue;
      }
      if (_segmentsIntersect(segmentStart, segmentEnd, last, candidate)) {
        return true;
      }
    }
    return false;
  }

  bool _segmentsIntersect(
    ll.LatLng a1,
    ll.LatLng a2,
    ll.LatLng b1,
    ll.LatLng b2,
  ) {
    final o1 = _orientation(a1, a2, b1);
    final o2 = _orientation(a1, a2, b2);
    final o3 = _orientation(b1, b2, a1);
    final o4 = _orientation(b1, b2, a2);

    return o1 != o2 && o3 != o4;
  }

  bool _segmentsIntersectInclusive(
    ll.LatLng a1,
    ll.LatLng a2,
    ll.LatLng b1,
    ll.LatLng b2,
  ) {
    final o1 = _orientation(a1, a2, b1);
    final o2 = _orientation(a1, a2, b2);
    final o3 = _orientation(b1, b2, a1);
    final o4 = _orientation(b1, b2, a2);

    if (o1 != o2 && o3 != o4) {
      return true;
    }

    if (o1 == 0 && _pointOnSegmentWorld(b1, a1, a2)) {
      return true;
    }
    if (o2 == 0 && _pointOnSegmentWorld(b2, a1, a2)) {
      return true;
    }
    if (o3 == 0 && _pointOnSegmentWorld(a1, b1, b2)) {
      return true;
    }
    if (o4 == 0 && _pointOnSegmentWorld(a2, b1, b2)) {
      return true;
    }

    return false;
  }

  bool _pointOnSegmentWorld(ll.LatLng point, ll.LatLng start, ll.LatLng end) {
    const epsilon = 1e-12;
    return point.longitude <= math.max(start.longitude, end.longitude) + epsilon &&
        point.longitude >= math.min(start.longitude, end.longitude) - epsilon &&
        point.latitude <= math.max(start.latitude, end.latitude) + epsilon &&
        point.latitude >= math.min(start.latitude, end.latitude) - epsilon;
  }

  bool _pointInPolygonWorld(ll.LatLng point, List<ll.LatLng> polygon) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final pi = polygon[i];
      final pj = polygon[j];
      if (_orientation(pj, pi, point) == 0 && _pointOnSegmentWorld(point, pj, pi)) {
        return true;
      }
      final intersects = ((pi.latitude > point.latitude) != (pj.latitude > point.latitude)) &&
          (point.longitude <
              (pj.longitude - pi.longitude) *
                      (point.latitude - pi.latitude) /
                      (pj.latitude - pi.latitude) +
                  pi.longitude);
      if (intersects) {
        inside = !inside;
      }
    }
    return inside;
  }

  int _orientation(ll.LatLng a, ll.LatLng b, ll.LatLng c) {
    final value = (b.longitude - a.longitude) * (c.latitude - a.latitude) -
        (b.latitude - a.latitude) * (c.longitude - a.longitude);
    if (value.abs() < 1e-12) {
      return 0;
    }
    return value > 0 ? 1 : 2;
  }

  List<ll.LatLng> _rdpSimplify(List<ll.LatLng> points, double epsilon) {
    if (points.length <= 2) {
      return List<ll.LatLng>.from(points);
    }

    var maxDistance = 0.0;
    var pivot = 0;
    for (var index = 1; index < points.length - 1; index++) {
      final distance = _perpendicularDistance(points[index], points.first, points.last);
      if (distance > maxDistance) {
        maxDistance = distance;
        pivot = index;
      }
    }

    if (maxDistance > epsilon) {
      final left = _rdpSimplify(points.sublist(0, pivot + 1), epsilon);
      final right = _rdpSimplify(points.sublist(pivot), epsilon);
      return [
        ...left.sublist(0, left.length - 1),
        ...right,
      ];
    }

    return [points.first, points.last];
  }

  double _perpendicularDistance(ll.LatLng point, ll.LatLng start, ll.LatLng end) {
    final dx = end.longitude - start.longitude;
    final dy = end.latitude - start.latitude;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) {
      return math.sqrt(
        math.pow(point.longitude - start.longitude, 2) +
            math.pow(point.latitude - start.latitude, 2),
      ).toDouble();
    }
    return ((dy * point.longitude -
                dx * point.latitude +
                end.longitude * start.latitude -
                end.latitude * start.longitude) /
            length)
        .abs();
  }

  _GeometryType _geometryForTool(_Tool? tool) {
    if (tool == null) {
      return _GeometryType.none;
    }
    return switch (tool) {
      _Tool.propertyLot || _Tool.building || _Tool.soil || _Tool.bedBox =>
        _GeometryType.polygon,
      _Tool.fence || _Tool.irrigation => _GeometryType.polyline,
      _Tool.plant => _GeometryType.point,
    };
  }

  bool _toolSupportsFreehand(_Tool? tool) {
    if (tool == null) {
      return false;
    }
    return switch (tool) {
      _Tool.propertyLot ||
      _Tool.building ||
      _Tool.soil ||
      _Tool.bedBox ||
      _Tool.fence ||
      _Tool.irrigation => true,
      _Tool.plant => false,
    };
  }

  bool _isSoilBrushStroke(_CanvasFeature feature) {
    return feature.tool == _Tool.soil && feature.properties['soilBrushStroke'] == '1';
  }

  double _soilBrushDiameterForFeature(_CanvasFeature feature) {
    final raw = feature.properties['brushDiameterPx'];
    final parsed = raw == null ? null : double.tryParse(raw);
    return (parsed ?? _soilBrushDiameterPx)
        .clamp(_soilBrushMinDiameterPx, _soilBrushMaxDiameterPx)
        .toDouble();
  }

  List<ll.LatLng> _sampleSoilStrokePoints(List<ll.LatLng> points) {
    if (points.length <= 2) {
      return List<ll.LatLng>.from(points);
    }

    final sampled = <ll.LatLng>[points.first];
    final minSpacing = (_soilBrushDiameterPx * 0.5).clamp(8.0, 28.0);

    for (var index = 1; index < points.length; index++) {
      final candidate = points[index];
      final previous = sampled.last;
      final previousScreen = _toScreen(previous);
      final candidateScreen = _toScreen(candidate);

      if (previousScreen == null || candidateScreen == null) {
        sampled.add(candidate);
        continue;
      }

      if ((candidateScreen - previousScreen).distance >= minSpacing) {
        sampled.add(candidate);
      }
    }

    if (sampled.last != points.last) {
      sampled.add(points.last);
    }

    if (sampled.length > 1400) {
      final stride = (sampled.length / 1200).ceil();
      final reduced = <ll.LatLng>[];
      for (var index = 0; index < sampled.length; index += stride) {
        reduced.add(sampled[index]);
      }
      if (reduced.last != sampled.last) {
        reduced.add(sampled.last);
      }
      return reduced;
    }

    return sampled;
  }

  bool _soilStrokeMaybeVisible(
    _CanvasFeature feature, {
    required double south,
    required double north,
    required double west,
    required double east,
  }) {
    if (!_isSoilBrushStroke(feature)) {
      return true;
    }
    final minLat = double.tryParse(feature.properties['minLat'] ?? '');
    final maxLat = double.tryParse(feature.properties['maxLat'] ?? '');
    final minLng = double.tryParse(feature.properties['minLng'] ?? '');
    final maxLng = double.tryParse(feature.properties['maxLng'] ?? '');
    if (minLat == null || maxLat == null || minLng == null || maxLng == null) {
      return true;
    }

    if (maxLat < south || minLat > north) {
      return false;
    }
    if (maxLng < west || minLng > east) {
      return false;
    }
    return true;
  }

  Map<String, String> _soilStrokeBoundsProperties(List<ll.LatLng> points) {
    if (points.isEmpty) {
      return const {};
    }
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    return {
      'minLat': minLat.toStringAsFixed(8),
      'maxLat': maxLat.toStringAsFixed(8),
      'minLng': minLng.toStringAsFixed(8),
      'maxLng': maxLng.toStringAsFixed(8),
    };
  }

  Color _colorForTool(_Tool tool) {
    return switch (tool) {
      _Tool.propertyLot => const Color(0xFF6ED46D),
      _Tool.building => const Color(0xFFE8B24A),
      _Tool.soil => const Color(0xFFA77248),
      _Tool.bedBox => const Color(0xFFE06A95),
      _Tool.fence => const Color(0xFFDEE3EB),
      _Tool.irrigation => const Color(0xFF58B7FF),
      _Tool.plant => const Color(0xFF7EE34A),
    };
  }

  Color _polygonOutlineColor(_Tool tool) {
    return switch (tool) {
      _Tool.propertyLot => Colors.black,
      _Tool.building => Colors.black,
      _Tool.bedBox => const Color(0xFF2D8B3F),
      _Tool.soil => const Color(0xFF7C5A3A),
      _Tool.fence || _Tool.irrigation || _Tool.plant => _colorForTool(tool),
    };
  }

  double _polygonOutlineWidth(_Tool tool, {required bool isSelected}) {
    final base = switch (tool) {
      _Tool.propertyLot => 9.0,
      _Tool.building => 2.0,
      _Tool.bedBox => 2.6,
      _Tool.soil => 2.0,
      _Tool.fence || _Tool.irrigation || _Tool.plant => 2.0,
    };
    return isSelected ? base + 1.2 : base;
  }

  Color _polylineColor(_Tool tool, {bool mapVisible = true}) {
    return switch (tool) {
      _Tool.irrigation => const Color(0xFF2D9CFF),
      _Tool.fence => mapVisible ? const Color(0xFFC7CDD6) : const Color(0xFF475569),
      _Tool.propertyLot || _Tool.building || _Tool.soil || _Tool.bedBox || _Tool.plant =>
        _colorForTool(tool),
    };
  }

  Color _draftStrokeColor(_Tool tool, {bool mapVisible = true}) {
    return switch (_geometryForTool(tool)) {
      _GeometryType.polygon => _polygonOutlineColor(tool),
      _GeometryType.polyline => _polylineColor(tool, mapVisible: mapVisible),
      _GeometryType.point || _GeometryType.none => _colorForTool(tool),
    };
  }

  double _draftStrokeWidth(_Tool tool) {
    return switch (_geometryForTool(tool)) {
      _GeometryType.polygon => _polygonOutlineWidth(tool, isSelected: false),
      _GeometryType.polyline => 3.0,
      _GeometryType.point || _GeometryType.none => 2.0,
    };
  }

  String _formatSegmentLength(double meters) {
    final feet = meters * _metersToFeet;
    if (feet >= 1000) {
      return '${feet.round()} ft';
    }
    if (feet >= 100) {
      return '${feet.toStringAsFixed(1)} ft';
    }
    return '${feet.toStringAsFixed(2)} ft';
  }

  String _formatArea(double squareMeters) {
    final squareFeet = squareMeters * _squareMetersToSquareFeet;
    final acres = squareMeters * _squareMetersToAcres;
    if (acres >= 0.1) {
      if (acres >= 10) {
        return '${acres.toStringAsFixed(1)} acres';
      }
      return '${acres.toStringAsFixed(2)} acres';
    }
    if (squareFeet >= 1000) {
      return '${squareFeet.round()} sq ft';
    }
    return '${squareFeet.toStringAsFixed(1)} sq ft';
  }

  bool _shouldShowEditOverlayForFeature(_CanvasFeature feature) {
    final activeTool = _activeTool;
    return activeTool != null && feature.tool == activeTool;
  }

  void _addSegmentLengthLabels({
    required List<Marker> markers,
    required List<ll.LatLng> points,
    required bool closeLoop,
  }) {
    if (points.length < 2) {
      return;
    }

    final segmentCount = closeLoop ? points.length : points.length - 1;
    for (var index = 0; index < segmentCount; index++) {
      final start = points[index];
      final end = points[(index + 1) % points.length];
      final startScreen = _toScreen(start);
      final endScreen = _toScreen(end);
      if (startScreen == null || endScreen == null) {
        continue;
      }

      final screenLength = (endScreen - startScreen).distance;
      if (screenLength < _segmentLabelMinPixels) {
        continue;
      }

      final meters = _distanceCalculator.as(ll.LengthUnit.Meter, start, end);
      final label = _formatSegmentLength(meters);
      final midpoint = ll.LatLng(
        (start.latitude + end.latitude) / 2,
        (start.longitude + end.longitude) / 2,
      );

      markers.add(
        Marker(
          point: midpoint,
          width: 156,
          height: 34,
          child: Transform.translate(
            offset: const Offset(0, -17),
            child: Center(child: _SegmentLengthBadge(label: label)),
          ),
        ),
      );
    }
  }

  void _addPolygonAreaLabel({
    required List<Marker> markers,
    required List<ll.LatLng> points,
  }) {
    if (points.length < 3) {
      return;
    }

    final center = _centroidWorld(points);
    if (center == null) {
      return;
    }

    final areaSquareMeters = _polygonAreaSquareMeters(points);
    if (areaSquareMeters <= 0) {
      return;
    }

    // Hide area labels more aggressively when the polygon is small on screen.
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    var visiblePoints = 0;
    for (final point in points) {
      final screen = _toScreen(point);
      if (screen == null) {
        continue;
      }
      visiblePoints++;
      minX = math.min(minX, screen.dx);
      maxX = math.max(maxX, screen.dx);
      minY = math.min(minY, screen.dy);
      maxY = math.max(maxY, screen.dy);
    }
    if (visiblePoints < 3) {
      return;
    }
    final boundsWidth = maxX - minX;
    final boundsHeight = maxY - minY;
    final boundsArea = boundsWidth * boundsHeight;
    if (boundsWidth < _areaLabelMinBoundsWidth ||
        boundsHeight < _areaLabelMinBoundsHeight ||
        boundsArea < _areaLabelMinBoundsArea) {
      return;
    }

    final label = _formatArea(areaSquareMeters);

    markers.add(
      Marker(
        point: center,
        width: 170,
        height: 38,
        child: Transform.translate(
          offset: const Offset(0, -19),
          child: Center(child: _SegmentLengthBadge(label: label)),
        ),
      ),
    );
  }

  ll.LatLng? _centroidWorld(List<ll.LatLng> points) {
    if (points.isEmpty) {
      return null;
    }
    var latitude = 0.0;
    var longitude = 0.0;
    for (final point in points) {
      latitude += point.latitude;
      longitude += point.longitude;
    }
    return ll.LatLng(latitude / points.length, longitude / points.length);
  }

  double _polygonAreaSquareMeters(List<ll.LatLng> points) {
    if (points.length < 3) {
      return 0;
    }

    var latitudeSum = 0.0;
    var longitudeSum = 0.0;
    for (final point in points) {
      latitudeSum += point.latitude;
      longitudeSum += point.longitude;
    }
    final latitudeOrigin = latitudeSum / points.length;
    final longitudeOrigin = longitudeSum / points.length;
    final latitudeRadians = latitudeOrigin * math.pi / 180;
    const earthRadiusMeters = 6378137.0;

    final projected = <Offset>[];
    for (final point in points) {
      final x = (point.longitude - longitudeOrigin) * math.pi / 180 * earthRadiusMeters * math.cos(latitudeRadians);
      final y = (point.latitude - latitudeOrigin) * math.pi / 180 * earthRadiusMeters;
      projected.add(Offset(x, y));
    }

    var area = 0.0;
    for (var index = 0; index < projected.length; index++) {
      final next = (index + 1) % projected.length;
      area += projected[index].dx * projected[next].dy - projected[next].dx * projected[index].dy;
    }
    return area.abs() * 0.5;
  }

  Map<String, String> _defaultPropertiesForTool(_Tool tool) {
    return switch (tool) {
      _Tool.propertyLot => {'name': 'Property'},
      _Tool.building => {
        'name': 'Building',
        'heightValue': '1',
        'heightUnit': 'stories',
      },
      _Tool.soil => {'name': 'Soil Area', 'soilType': 'Topsoil'},
      _Tool.bedBox => {'name': 'Bed / Box'},
      _Tool.fence => {
        'name': 'Fence',
        'fenceType': 'Chain link',
        'heightValue': '6',
        'heightUnit': 'ft',
      },
      _Tool.irrigation => {'name': 'Irrigation Run', 'irrigationType': 'Drip'},
      _Tool.plant => {
        'name': _defaultPlantKind ?? 'Plant',
        'plantKind': _defaultPlantKind ?? 'Plant',
      },
    };
  }

  String _toolLabel(_Tool tool) {
    return switch (tool) {
      _Tool.propertyLot => 'Property/Lot',
      _Tool.building => 'Building',
      _Tool.soil => 'Soil',
      _Tool.bedBox => 'Bed/Box',
      _Tool.fence => 'Fence',
      _Tool.irrigation => 'Irrigation',
      _Tool.plant => 'Plant',
    };
  }

  IconData _toolIcon(_Tool tool) {
    return switch (tool) {
      _Tool.propertyLot => Icons.crop_square,
      _Tool.building => Icons.cottage,
      _Tool.soil => Icons.brush,
      _Tool.bedBox => Icons.grid_view,
      _Tool.fence => Icons.linear_scale,
      _Tool.irrigation => Icons.water_drop,
      _Tool.plant => Icons.local_florist,
    };
  }

  String get _statusLine {
    String withSnapHints(String base) {
      final bypass = _snapOverrideHeld ? '  |  Alt bypass active' : '  |  hold Alt to bypass';
      return '$base  |  angle ${_angleSnapEnabled ? 'on' : 'off'}  |  vertex ${_vertexSnapEnabled ? 'on' : 'off'}$bypass';
    }

    if (_statusMessage != null) {
      return withSnapHints(_statusMessage!);
    }

    if (_spaceHeld || _activeTool == null) {
      return withSnapHints('No tool selected. Tap a shape to edit properties, drag to pan.');
    }

    final base = switch (_activeTool!) {
      _Tool.propertyLot || _Tool.building || _Tool.bedBox => _draftPoints.isEmpty
          ? 'Click to add vertices. Drag for freehand. Leaving the tool auto-closes the shape.'
          : _draftPoints.length < 3
              ? '${_draftPoints.length} points. Need ${3 - _draftPoints.length} more to close.'
              : '${_draftPoints.length} points. Click any existing draft vertex or press Enter to close.',
      _Tool.soil => 'Drag to paint a soil area. Tap an existing feature to edit it.',
      _Tool.fence || _Tool.irrigation => _draftPoints.isEmpty
          ? 'Click to add a line vertex. Drag for freehand. Leaving the tool finishes the line.'
          : '${_draftPoints.length} points in line. Press Enter to finish.',
      _Tool.plant => _defaultPlantKind == null
          ? 'Click to place a plant. The first placement asks for plant type.'
          : 'Click to place $_defaultPlantKind. Use the plant chip to change it.',
    };
    return withSnapHints(base);
  }

  int get _mapFlags {
    final allWithoutDoubleTap = InteractiveFlag.all & ~InteractiveFlag.doubleTapZoom;
    if (_spaceHeld || _activeTool == null) {
      return allWithoutDoubleTap;
    }

    if (_geometryForTool(_activeTool) == _GeometryType.none) {
      return allWithoutDoubleTap;
    }

    return InteractiveFlag.pinchZoom |
        InteractiveFlag.pinchMove |
        InteractiveFlag.scrollWheelZoom;
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 840;
    final canvas = _buildCanvas();

    // Listen for property edits made in TableScreen and mirror them back into
    // _features so the canvas stays in sync.
    ref.listen<List<CanvasFeatureSnapshot>>(canvasStateProvider, (_, snapshots) {
      if (!mounted) {
        return;
      }
      var changed = false;
      for (final snapshot in snapshots) {
        final index = _features.indexWhere((feature) => feature.id == snapshot.id);
        if (index == -1) {
          continue;
        }
        final existing = _features[index];
        final incoming = snapshot.properties;
        final current = existing.properties;
        final differs = incoming.length != current.length ||
            incoming.entries.any((entry) => current[entry.key] != entry.value);
        if (!differs) {
          continue;
        }
        _features[index] = existing.copyWith(properties: Map<String, String>.from(incoming));
        changed = true;
      }
      if (changed) {
        setState(() {
          _statusMessage = 'Updated feature properties from table.';
        });
        _syncToProvider();
      }
    });

    return ColoredBox(
      color: const Color(0xFFF6F7F9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSecondaryToolbar(isDesktop: isDesktop),
          Expanded(
            child: isDesktop
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPrimaryToolbar(isDesktop: true),
                      Expanded(child: canvas),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPrimaryToolbar(isDesktop: false),
                      Expanded(child: canvas),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas() {
    final polygons = <Polygon>[];
    final polylines = <Polyline>[];
    final markers = <Marker>[];
    final soilStrokes = <_SoilStrokeLayerData>[];
    List<ll.LatLng>? soilPreviewPoints;
    double? soilPreviewDiameter;
    final showVertexMarkers = _activeTool != null;
    final camera = _liveCamera();
    final visibleBounds = camera?.visibleBounds;

    for (final feature in _features) {
      final isSelected = feature.id == _selectedFeatureId;
      final showEditOverlay = _shouldShowEditOverlayForFeature(feature);
      switch (feature.geometryType) {
        case _GeometryType.polygon:
          polygons.add(
            Polygon(
              points: feature.points,
              color: feature.color.withValues(alpha: feature.tool == _Tool.soil ? 0.24 : 0.15),
              borderColor: _polygonOutlineColor(feature.tool),
              borderStrokeWidth: _polygonOutlineWidth(feature.tool, isSelected: isSelected),
            ),
          );
        case _GeometryType.polyline:
          if (_isSoilBrushStroke(feature)) {
            if (visibleBounds != null &&
                !_soilStrokeMaybeVisible(
                  feature,
                  south: visibleBounds.south,
                  north: visibleBounds.north,
                  west: visibleBounds.west,
                  east: visibleBounds.east,
                )) {
              break;
            }
            soilStrokes.add(
              _SoilStrokeLayerData(
                points: feature.points,
                diameter: _soilBrushDiameterForFeature(feature),
              ),
            );
          } else {
            polylines.add(
              Polyline(
                points: feature.points,
                color: _polylineColor(feature.tool, mapVisible: _showMapLayer),
                strokeWidth: isSelected ? 4 : 3,
              ),
            );
          }
        case _GeometryType.point:
          markers.add(
            Marker(
              point: feature.points.first,
              width: 34,
              height: 34,
              child: _PlantMarker(
                selected: isSelected,
                label: feature.properties['plantKind'] ?? 'Plant',
              ),
            ),
          );
        case _GeometryType.none:
          break;
      }

      if (showEditOverlay &&
          feature.geometryType == _GeometryType.polygon &&
          feature.tool != _Tool.soil) {
        _addSegmentLengthLabels(
          markers: markers,
          points: feature.points,
          closeLoop: true,
        );
        _addPolygonAreaLabel(
          markers: markers,
          points: feature.points,
        );
      } else if (showEditOverlay &&
          feature.geometryType == _GeometryType.polyline &&
          !_isSoilBrushStroke(feature)) {
        _addSegmentLengthLabels(
          markers: markers,
          points: feature.points,
          closeLoop: false,
        );
      }

      if (showEditOverlay &&
          feature.geometryType != _GeometryType.point &&
          feature.tool != _Tool.soil &&
          !_isSoilBrushStroke(feature)) {
        for (var index = 0; index < feature.points.length; index++) {
          markers.add(
            Marker(
              point: feature.points[index],
              width: 14,
              height: 14,
              child: _VertexDot(selected: isSelected),
            ),
          );
        }
      }

      if (showEditOverlay &&
          isSelected &&
          feature.geometryType == _GeometryType.polygon &&
          (feature.tool == _Tool.building || feature.tool == _Tool.bedBox)) {
        final handles = _transformHandlesForFeature(feature);
        final scaleScreen = handles.$1;
        final rotateScreen = handles.$2;
        if (scaleScreen != null) {
          final scaleWorld = _toLatLng(scaleScreen);
          if (scaleWorld != null) {
            markers.add(
              Marker(
                point: scaleWorld,
                width: 22,
                height: 22,
                child: const _HandleDot(icon: Icons.open_in_full),
              ),
            );
          }
        }
        if (rotateScreen != null) {
          final rotateWorld = _toLatLng(rotateScreen);
          if (rotateWorld != null) {
            markers.add(
              Marker(
                point: rotateWorld,
                width: 22,
                height: 22,
                child: const _HandleDot(icon: Icons.rotate_right),
              ),
            );
          }
        }
      }
    }

    final activeTool = _activeTool;

    final draftPreview = [
      ..._draftPoints,
      ..._freehandBuffer,
    ];

    final hoverPoint = _hoverDraftPoint;
    if (_freehandBuffer.isEmpty && hoverPoint != null && _draftPoints.isNotEmpty) {
      draftPreview.add(hoverPoint);
    }

    if (draftPreview.length >= 2) {
      final strokeTool = activeTool;
      if (strokeTool == _Tool.soil) {
        soilPreviewPoints = List<ll.LatLng>.from(draftPreview);
        soilPreviewDiameter = _soilBrushDiameterPx;
      } else {
        polylines.add(
          Polyline(
            points: draftPreview,
            color: strokeTool == null
                ? Colors.white
                : _draftStrokeColor(strokeTool, mapVisible: _showMapLayer),
            strokeWidth: strokeTool == null ? 2.2 : _draftStrokeWidth(strokeTool),
          ),
        );
      }
      if (showVertexMarkers && strokeTool != _Tool.soil) {
        _addSegmentLengthLabels(
          markers: markers,
          points: draftPreview,
          closeLoop: false,
        );
      }
    }

    if (activeTool != null &&
      activeTool != _Tool.soil &&
      _geometryForTool(activeTool) == _GeometryType.polygon &&
        draftPreview.length >= 3) {
      polygons.add(
        Polygon(
          points: draftPreview,
          color: _colorForTool(activeTool).withValues(alpha: 0.08),
          borderColor: _draftStrokeColor(activeTool),
          borderStrokeWidth: _draftStrokeWidth(activeTool),
        ),
      );
      if (showVertexMarkers) {
        _addPolygonAreaLabel(
          markers: markers,
          points: draftPreview,
        );
      }
    }

    if (showVertexMarkers && activeTool != _Tool.soil) {
      for (var index = 0; index < _draftPoints.length; index++) {
        markers.add(
          Marker(
            point: _draftPoints[index],
            width: index == 0 && _draftPoints.length >= 3 ? 20 : 14,
            height: index == 0 && _draftPoints.length >= 3 ? 20 : 14,
            child: _VertexDot(
              selected: true,
              accent: index == 0 && _draftPoints.length >= 3,
            ),
          ),
        );
      }
    }

    return Stack(
      children: [
        const Positioned.fill(
          child: ColoredBox(color: Colors.white),
        ),
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _defaultCenter,
            initialZoom: _defaultZoom,
            interactionOptions: InteractionOptions(flags: _mapFlags),
            onMapReady: () {
              _updateCameraForUi(force: true);
            },
            onPositionChanged: (_, __) {
              _updateCameraForUi();
            },
          ),
          children: [
            if (_showMapLayer)
              TileLayer(
                urlTemplate:
                    'https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                userAgentPackageName: 'gardening_app',
              ),
            if (polygons.isNotEmpty) PolygonLayer(polygons: polygons),
            if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
            if (markers.isNotEmpty) MarkerLayer(markers: markers),
          ],
        ),
        if (camera != null && (soilStrokes.isNotEmpty || (soilPreviewPoints?.isNotEmpty ?? false)))
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SoilStrokesPainter(
                    camera: camera,
                    strokes: soilStrokes,
                    previewPoints: soilPreviewPoints,
                    previewDiameter: soilPreviewDiameter,
                  ),
                ),
              ),
            ),
          ),
        if (camera != null)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GridPainter(
                  camera: camera,
                  showMapLayer: _showMapLayer,
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: MouseRegion(
            opaque: false,
            cursor: _canvasCursor,
            onExit: (_) => _clearHoverState(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerHover: _onPointerHover,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
            ),
          ),
        ),
        if (_activeTool == _Tool.soil && _hoverCanvasPosition != null)
          Positioned(
            left: _hoverCanvasPosition!.dx - _soilBrushDiameterPx / 2,
            top: _hoverCanvasPosition!.dy - _soilBrushDiameterPx / 2,
            child: IgnorePointer(
              child: _SoilBrushCursor(diameter: _soilBrushDiameterPx),
            ),
          ),
        Positioned(
          right: 12,
          top: 12,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFD8E0EA)),
                boxShadow: const [
                  BoxShadow(color: Color(0x140F172A), blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Text(
                  _formatGridSize(
                    camera != null
                        ? _effectiveGridIntervalForCamera(camera)
                        : _gridIntervalForZoom(_camera?.zoom ?? _defaultZoom),
                  ),
                  style: const TextStyle(
                    color: Color(0xFF1F2937),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFD8E0EA)),
                boxShadow: const [
                  BoxShadow(color: Color(0x140F172A), blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Text(
                  _statusLine,
                  style: const TextStyle(
                    color: Color(0xFF1F2937),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSecondaryToolbar({required bool isDesktop}) {
    final toolbarTheme = Theme.of(context).copyWith(
      colorScheme: Theme.of(context).colorScheme.copyWith(
            surface: const Color(0xFF111827),
            onSurface: const Color(0xFFE5E7EB),
            primary: const Color(0xFFA5B4FC),
            onPrimary: const Color(0xFF0B1220),
          ),
      inputDecorationTheme: InputDecorationTheme(
        labelStyle: const TextStyle(color: Color(0xFFCBD5E1)),
        filled: true,
        fillColor: const Color(0xFF1F2937),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF475569)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF475569)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFA5B4FC)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFE5E7EB),
          side: const BorderSide(color: Color(0xFF475569)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFA5B4FC),
          foregroundColor: const Color(0xFF0B1220),
        ),
      ),
      chipTheme: Theme.of(context).chipTheme.copyWith(
            side: const BorderSide(color: Color(0xFF475569)),
            labelStyle: const TextStyle(color: Color(0xFFE5E7EB)),
            backgroundColor: const Color(0xFF1F2937),
            selectedColor: const Color(0xFFA5B4FC),
          ),
      sliderTheme: Theme.of(context).sliderTheme.copyWith(
            activeTrackColor: const Color(0xFFA5B4FC),
            inactiveTrackColor: const Color(0xFF475569),
            thumbColor: const Color(0xFFA5B4FC),
          ),
    );

    final children = <Widget>[
      SizedBox(
        width: 220,
        child: TextField(
          controller: _layoutNameController,
          style: const TextStyle(color: Color(0xFFE5E7EB)),
          decoration: InputDecoration(
            isDense: true,
            labelText: 'Layout Name',
          ),
        ),
      ),
      FilledButton.tonalIcon(
        onPressed: _isPersisting ? null : _saveCurrentLayout,
        icon: const Icon(Icons.save),
        label: const Text('Save'),
      ),
      OutlinedButton.icon(
        onPressed: _isPersisting ? null : _openLayoutPicker,
        icon: const Icon(Icons.folder_open),
        label: const Text('Open'),
      ),
      FilterChip(
        selected: _angleSnapEnabled,
        label: const Text('Angle Snap'),
        onSelected: (value) {
          setState(() {
            _angleSnapEnabled = value;
            _statusMessage = 'Angle snap ${value ? 'enabled' : 'disabled'}.';
          });
        },
      ),
      FilterChip(
        selected: _vertexSnapEnabled,
        label: const Text('Vertex Snap'),
        onSelected: (value) {
          setState(() {
            _vertexSnapEnabled = value;
            _statusMessage = 'Vertex snap ${value ? 'enabled' : 'disabled'}.';
          });
        },
      ),
      FilterChip(
        selected: _showMapLayer,
        label: const Text('Satellite'),
        onSelected: (value) {
          setState(() {
            _showMapLayer = value;
            _statusMessage = value ? 'Map shown.' : 'Map hidden.';
          });
        },
      ),
      if (_activeTool == _Tool.soil)
        SizedBox(
          width: 240,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF475569)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.brush, size: 18, color: Color(0xFFD6B38C)),
                  const SizedBox(width: 6),
                  const Text(
                    'Brush',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFE5E7EB),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      min: _soilBrushMinDiameterPx,
                      max: _soilBrushMaxDiameterPx,
                      divisions: 31,
                      value: _soilBrushDiameterPx,
                      label: '${_soilBrushDiameterPx.round()} px',
                      onChanged: (value) {
                        setState(() {
                          _soilBrushDiameterPx = value;
                        });
                      },
                    ),
                  ),
                  Text(
                    '${_soilBrushDiameterPx.round()}px',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFE5E7EB),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      FilledButton.tonalIcon(
        onPressed: _moveToCurrentLocation,
        icon: const Icon(Icons.my_location),
        label: const Text('Locate'),
      ),
      FilledButton.tonalIcon(
        onPressed: _draftPoints.isEmpty ? null : () => _finalizeDraft(manualClose: true),
        icon: const Icon(Icons.check_circle_outline),
        label: const Text('Finish'),
      ),
      OutlinedButton.icon(
        onPressed: _draftPoints.isEmpty ? null : _clearDraft,
        icon: const Icon(Icons.close),
        label: const Text('Cancel'),
      ),
      OutlinedButton.icon(
        onPressed: _activeTool == null ? null : _deselectTool,
        icon: const Icon(Icons.cancel),
        label: const Text('No Tool'),
      ),
    ];

    return Theme(
      data: toolbarTheme,
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF111827)),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryToolbar({required bool isDesktop}) {
    final tools = [
      _Tool.propertyLot,
      _Tool.building,
      _Tool.soil,
      _Tool.bedBox,
      _Tool.fence,
      _Tool.irrigation,
      _Tool.plant,
    ];

    final toolbarChildren = <Widget>[
      for (final tool in tools)
        Padding(
          padding: EdgeInsets.only(bottom: isDesktop ? 6 : 0, right: isDesktop ? 0 : 6),
          child: _ToolButton(
            icon: _toolIcon(tool),
            label: _toolLabel(tool),
            tooltip: '${_toolLabel(tool)} tool',
            selected: _activeTool == tool,
            compact: !isDesktop,
            onTap: () => _switchTool(tool),
          ),
        ),
      if (_activeTool == _Tool.plant)
        Padding(
          padding: EdgeInsets.only(top: isDesktop ? 10 : 0, left: isDesktop ? 0 : 6),
          child: FilledButton.tonalIcon(
            onPressed: () async {
              final plantKind = await _showPlantKindDialog();
              if (!mounted || plantKind == null || plantKind.isEmpty) {
                return;
              }
              setState(() {
                _defaultPlantKind = plantKind;
                _statusMessage = 'Default plant set to $plantKind.';
              });
            },
            icon: const Icon(Icons.local_florist),
            label: Text(_defaultPlantKind ?? 'Choose Plant'),
          ),
        ),
      if (!isDesktop && !kIsWeb && _activeTool == _Tool.plant)
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: FilledButton.tonalIcon(
            onPressed: _capturePlantAtCurrentLocation,
            icon: const Icon(Icons.add_a_photo),
            label: const Text('Capture Plant'),
          ),
        ),
    ];

    return Theme(
      data: Theme.of(context).copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFA5B4FC),
            foregroundColor: const Color(0xFF0B1220),
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF0F172A)),
        child: SafeArea(
          bottom: !isDesktop,
          right: isDesktop,
          child: SizedBox(
            width: isDesktop ? 108 : null,
            child: SingleChildScrollView(
              scrollDirection: isDesktop ? Axis.vertical : Axis.horizontal,
              padding: EdgeInsets.all(isDesktop ? 10 : 8),
              child: isDesktop
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: toolbarChildren,
                    )
                  : Row(children: toolbarChildren),
            ),
          ),
        ),
      ),
    );
  }
}

class _VertexDot extends StatelessWidget {
  const _VertexDot({required this.selected, this.accent = false});

  final bool selected;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent ? Colors.amber : Colors.white,
        border: Border.all(
          color: selected ? Colors.black : const Color(0xFF94A3B8),
          width: selected ? 2 : 1,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x77000000), blurRadius: 4),
        ],
      ),
    );
  }
}

class _SegmentLengthBadge extends StatelessWidget {
  const _SegmentLengthBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFD8E0EA)),
          boxShadow: const [
            BoxShadow(color: Color(0x140F172A), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: const TextStyle(
              color: Color(0xFF1F2937),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlantMarker extends StatelessWidget {
  const _PlantMarker({required this.selected, required this.label});

  final bool selected;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Icon(
        Icons.local_florist,
        size: selected ? 28 : 24,
        color: selected ? Colors.white : const Color(0xFF90EE62),
      ),
    );
  }
}

class _HandleDot extends StatelessWidget {
  const _HandleDot({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF2A56FF),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x88000000), blurRadius: 4),
        ],
      ),
      child: Icon(icon, size: 13, color: Colors.white),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.camera,
    required this.showMapLayer,
  });

  final MapCamera camera;
  final bool showMapLayer;

  double _gridIntervalForZoom(double zoom) {
    if (zoom >= 23) {
      return 0.00000125;
    } else if (zoom >= 22) {
      return 0.0000025;
    } else if (zoom >= 20) {
      return 0.00001;
    } else if (zoom >= 18) {
      return 0.00005;
    } else if (zoom >= 16) {
      return 0.0001;
    } else if (zoom >= 14) {
      return 0.0005;
    } else if (zoom >= 12) {
      return 0.001;
    } else if (zoom >= 10) {
      return 0.005;
    } else if (zoom >= 8) {
      return 0.01;
    } else if (zoom >= 6) {
      return 0.1;
    } else {
      return 1.0;
    }
  }

  double _effectiveGridInterval(Size size) {
    var interval = _gridIntervalForZoom(camera.zoom);
    const minPixelSpacing = 28.0;

    final center = camera.center;
    final centerScreen = camera.latLngToScreenOffset(center);
    var latSpacingPx = (camera
            .latLngToScreenOffset(ll.LatLng(center.latitude + interval, center.longitude)) -
        centerScreen)
        .distance;
    var lngSpacingPx = (camera
            .latLngToScreenOffset(ll.LatLng(center.latitude, center.longitude + interval)) -
        centerScreen)
        .distance;

    var guard = 0;
    while ((latSpacingPx < minPixelSpacing || lngSpacingPx < minPixelSpacing) && guard < 16) {
      interval *= 2;
      latSpacingPx = (camera
              .latLngToScreenOffset(ll.LatLng(center.latitude + interval, center.longitude)) -
          centerScreen)
          .distance;
      lngSpacingPx = (camera
              .latLngToScreenOffset(ll.LatLng(center.latitude, center.longitude + interval)) -
          centerScreen)
          .distance;
      guard++;
    }

    return interval;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final topLeft = camera.screenOffsetToLatLng(Offset.zero);
    final bottomRight = camera.screenOffsetToLatLng(Offset(size.width, size.height));

    final minLat = math.min(topLeft.latitude, bottomRight.latitude);
    final maxLat = math.max(topLeft.latitude, bottomRight.latitude);
    final minLng = math.min(topLeft.longitude, bottomRight.longitude);
    final maxLng = math.max(topLeft.longitude, bottomRight.longitude);

    final interval = _effectiveGridInterval(size);
    final paint = Paint()
      ..color = const Color(0x2A0F172A)
      ..strokeWidth = 0.65;

    var lat = (minLat / interval).floor() * interval;
    while (lat <= maxLat + interval) {
      final left = camera.latLngToScreenOffset(ll.LatLng(lat, minLng));
      final right = camera.latLngToScreenOffset(ll.LatLng(lat, maxLng));
      canvas.drawLine(Offset(0, left.dy), Offset(size.width, right.dy), paint);
      lat += interval;
    }

    var lng = (minLng / interval).floor() * interval;
    while (lng <= maxLng + interval) {
      final top = camera.latLngToScreenOffset(ll.LatLng(maxLat, lng));
      final bottom = camera.latLngToScreenOffset(ll.LatLng(minLat, lng));
      canvas.drawLine(Offset(top.dx, 0), Offset(bottom.dx, size.height), paint);
      lng += interval;
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) {
    return oldDelegate.camera.zoom != camera.zoom ||
        oldDelegate.camera.center != camera.center ||
        oldDelegate.camera.rotation != camera.rotation ||
        oldDelegate.showMapLayer != showMapLayer;
  }
}

class _SoilBrushCursor extends StatelessWidget {
  const _SoilBrushCursor({required this.diameter});

  final double diameter;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: diameter,
      height: diameter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x4DA77248),
          border: Border.all(color: const Color(0xCC7C5A3A), width: 1),
        ),
      ),
    );
  }
}

void _paintSoilStamp(Canvas canvas, Size size, int seed) {
  final center = Offset(size.width / 2, size.height / 2);
  final radius = math.min(size.width, size.height) / 2;

  const baseAlpha = 0.62;
  final radial = Paint()
    ..shader = RadialGradient(
      colors: [
        const Color(0xFF8B6443).withValues(alpha: baseAlpha + 0.12),
        const Color(0xFFA77248).withValues(alpha: baseAlpha),
        const Color(0xFF6F4A2C).withValues(alpha: baseAlpha - 0.12),
      ],
    ).createShader(Rect.fromCircle(center: center, radius: radius));

  canvas.drawCircle(center, radius, radial);

  final rng = math.Random(seed);
  final dotPaint = Paint();
  final speckleCount = (radius * 0.9).round().clamp(6, 26);
  for (var i = 0; i < speckleCount; i++) {
    final angle = rng.nextDouble() * math.pi * 2;
    final dist = rng.nextDouble() * radius * 0.85;
    final point = Offset(
      center.dx + math.cos(angle) * dist,
      center.dy + math.sin(angle) * dist,
    );
    final dotRadius = 0.6 + rng.nextDouble() * 1.1;
    dotPaint.color = (rng.nextBool() ? const Color(0xFF5A3D24) : const Color(0xFFC08B61))
        .withValues(alpha: 0.33);
    canvas.drawCircle(point, dotRadius, dotPaint);
  }
}

class _SoilStrokesPainter extends CustomPainter {
  const _SoilStrokesPainter({
    required this.camera,
    required this.strokes,
    required this.previewPoints,
    required this.previewDiameter,
  });

  final MapCamera camera;
  final List<_SoilStrokeLayerData> strokes;
  final List<ll.LatLng>? previewPoints;
  final double? previewDiameter;

  @override
  void paint(Canvas canvas, Size size) {
    final drawBounds = Rect.fromLTWH(0, 0, size.width, size.height);

    void drawStroke(List<ll.LatLng> points, double diameter) {
      if (points.isEmpty) {
        return;
      }

      final cullPadding = diameter + 4;
      final minSpacing = (diameter * 0.22).clamp(3.0, 14.0);
      Offset? lastDrawn;

      for (var index = 0; index < points.length; index++) {
        final offset = camera.latLngToScreenOffset(points[index]);

        final inBounds = offset.dx >= -cullPadding &&
            offset.dx <= drawBounds.width + cullPadding &&
            offset.dy >= -cullPadding &&
            offset.dy <= drawBounds.height + cullPadding;
        if (!inBounds) {
          continue;
        }

        if (lastDrawn != null && (offset - lastDrawn).distance < minSpacing) {
          continue;
        }
        lastDrawn = offset;

        canvas.save();
        canvas.translate(offset.dx - diameter / 2, offset.dy - diameter / 2);
        _paintSoilStamp(canvas, Size(diameter, diameter), index);
        canvas.restore();
      }
    }

    for (final stroke in strokes) {
      drawStroke(stroke.points, stroke.diameter);
    }

    final preview = previewPoints;
    final previewDiameterValue = previewDiameter;
    if (preview != null && preview.isNotEmpty && previewDiameterValue != null) {
      drawStroke(preview, previewDiameterValue);
    }
  }

  @override
  bool shouldRepaint(covariant _SoilStrokesPainter oldDelegate) {
    return oldDelegate.camera.center != camera.center ||
        oldDelegate.camera.zoom != camera.zoom ||
        oldDelegate.strokes.length != strokes.length ||
        oldDelegate.previewPoints?.length != previewPoints?.length ||
        oldDelegate.previewDiameter != previewDiameter;
  }
}

class _FeatureEditorSheet extends StatefulWidget {
  const _FeatureEditorSheet({required this.feature, required this.toolLabel});

  final _CanvasFeature feature;
  final String toolLabel;

  @override
  State<_FeatureEditorSheet> createState() => _FeatureEditorSheetState();
}

class _FeatureEditorSheetState extends State<_FeatureEditorSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _heightController;
  late final TextEditingController _typeController;
  late final TextEditingController _plantKindController;

  late String _heightUnit;

  @override
  void initState() {
    super.initState();
    final properties = widget.feature.properties;
    _nameController = TextEditingController(text: properties['name'] ?? widget.toolLabel);
    _heightController = TextEditingController(text: properties['heightValue'] ?? '');
    _typeController = TextEditingController(
      text: properties['fenceType'] ?? properties['irrigationType'] ?? properties['soilType'] ?? '',
    );
    _plantKindController = TextEditingController(text: properties['plantKind'] ?? '');
    _heightUnit = properties['heightUnit'] ?? 'ft';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _heightController.dispose();
    _typeController.dispose();
    _plantKindController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context);

    return Padding(
      padding: EdgeInsets.only(bottom: insets.bottom),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFFF8FAFC),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.toolLabel,
                style: const TextStyle(
                  color: Color(0xFF111827),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _sheetField(controller: _nameController, label: 'Name'),
              if (widget.feature.tool == _Tool.building) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _sheetField(controller: _heightController, label: 'Height'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _heightUnit,
                        dropdownColor: Colors.white,
                        decoration: _inputDecoration('Unit'),
                        items: const [
                          DropdownMenuItem(value: 'ft', child: Text('ft')),
                          DropdownMenuItem(value: 'm', child: Text('m')),
                          DropdownMenuItem(value: 'stories', child: Text('stories')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _heightUnit = value;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
              if (widget.feature.tool == _Tool.fence) ...[
                const SizedBox(height: 10),
                _sheetField(controller: _typeController, label: 'Fence Type'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _sheetField(controller: _heightController, label: 'Height'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _heightUnit,
                        dropdownColor: Colors.white,
                        decoration: _inputDecoration('Unit'),
                        items: const [
                          DropdownMenuItem(value: 'ft', child: Text('ft')),
                          DropdownMenuItem(value: 'm', child: Text('m')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _heightUnit = value;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
              if (widget.feature.tool == _Tool.irrigation) ...[
                const SizedBox(height: 10),
                _sheetField(controller: _typeController, label: 'Irrigation Type'),
              ],
              if (widget.feature.tool == _Tool.soil) ...[
                const SizedBox(height: 10),
                _sheetField(controller: _typeController, label: 'Soil Type'),
              ],
              if (widget.feature.tool == _Tool.plant) ...[
                const SizedBox(height: 10),
                _sheetField(controller: _plantKindController, label: 'Plant Kind'),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final properties = Map<String, String>.from(widget.feature.properties)
                          ..['name'] = _nameController.text.trim().isEmpty
                              ? widget.toolLabel
                              : _nameController.text.trim();

                        switch (widget.feature.tool) {
                          case _Tool.building:
                            properties['heightValue'] = _heightController.text.trim();
                            properties['heightUnit'] = _heightUnit;
                          case _Tool.fence:
                            properties['fenceType'] = _typeController.text.trim();
                            properties['heightValue'] = _heightController.text.trim();
                            properties['heightUnit'] = _heightUnit;
                          case _Tool.irrigation:
                            properties['irrigationType'] = _typeController.text.trim();
                          case _Tool.soil:
                            properties['soilType'] = _typeController.text.trim();
                          case _Tool.plant:
                            properties['plantKind'] = _plantKindController.text.trim();
                            if (_plantKindController.text.trim().isNotEmpty &&
                                _nameController.text.trim().isEmpty) {
                              properties['name'] = _plantKindController.text.trim();
                            }
                          case _Tool.propertyLot:
                          case _Tool.bedBox:
                            break;
                        }

                        Navigator.of(context).pop(properties);
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetField({required TextEditingController controller, required String label}) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: Color(0xFF111827)),
      decoration: _inputDecoration(label),
    );
  }

  InputDecoration _inputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF667085)),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD0D7E2)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF5C7CFA)),
      ),
    );
  }
}
