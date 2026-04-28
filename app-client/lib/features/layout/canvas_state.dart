import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' as ll;

/// A read-only snapshot of a canvas feature, shared between LayoutScreen and
/// TableScreen via [canvasStateProvider].
class CanvasFeatureSnapshot {
  const CanvasFeatureSnapshot({
    required this.id,
    required this.toolKey,
    required this.toolLabel,
    required this.toolIcon,
    required this.geometryType,
    required this.fillColor,
    required this.outlineColor,
    required this.outlineWidth,
    required this.points,
    required this.properties,
  });

  /// Unique feature ID.
  final String id;

  /// Enum name: 'propertyLot', 'building', 'soil', etc.
  final String toolKey;

  /// Human-readable label: 'Property/Lot', 'Building', etc.
  final String toolLabel;

  /// Icon for the tool type.
  final IconData toolIcon;

  /// 'polygon', 'polyline', or 'point'.
  final String geometryType;

  /// Primary fill colour.
  final Color fillColor;

  /// Stroke / outline colour.
  final Color outlineColor;

  /// Stroke width (pre-computed for the preview).
  final double outlineWidth;

  /// Geographic coordinates of the feature's vertices.
  final List<ll.LatLng> points;

  /// Editable properties (name, plantKind, heightValue, etc.).
  final Map<String, String> properties;

  CanvasFeatureSnapshot copyWith({Map<String, String>? properties}) {
    return CanvasFeatureSnapshot(
      id: id,
      toolKey: toolKey,
      toolLabel: toolLabel,
      toolIcon: toolIcon,
      geometryType: geometryType,
      fillColor: fillColor,
      outlineColor: outlineColor,
      outlineWidth: outlineWidth,
      points: points,
      properties: properties ?? this.properties,
    );
  }
}

/// Notifier that holds the current set of canvas features.
///
/// [LayoutScreen] calls [setFeatures] whenever its internal list changes.
/// [TableScreen] calls [updateFeatureProperties] to push edits back;
/// [LayoutScreen] listens to the provider and mirrors those changes into
/// its private state.
class CanvasStateNotifier extends Notifier<List<CanvasFeatureSnapshot>> {
  @override
  List<CanvasFeatureSnapshot> build() => const [];

  /// Full replacement — called by LayoutScreen after every features mutation.
  void setFeatures(List<CanvasFeatureSnapshot> features) {
    state = List.unmodifiable(features);
  }

  /// Partial update — called by TableScreen when the user edits a feature's
  /// properties in the detail sheet.
  void updateFeatureProperties(String id, Map<String, String> properties) {
    state = [
      for (final f in state)
        if (f.id == id) f.copyWith(properties: Map.unmodifiable(properties)) else f,
    ];
  }
}

final canvasStateProvider =
    NotifierProvider<CanvasStateNotifier, List<CanvasFeatureSnapshot>>(
  CanvasStateNotifier.new,
);
