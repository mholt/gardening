import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' as ll;

import 'canvas_state.dart';

// ---------------------------------------------------------------------------
// Main screen
// ---------------------------------------------------------------------------

class TableScreen extends ConsumerWidget {
  const TableScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final features = ref.watch(canvasStateProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          features.isEmpty ? 'Features' : 'Features (${features.length})',
        ),
      ),
      body: features.isEmpty
          ? _EmptyState()
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: features.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 80),
              itemBuilder: (context, index) {
                return _FeatureRow(
                  feature: features[index],
                  onTap: () => _openDetail(context, ref, features[index]),
                );
              },
            ),
    );
  }

  void _openDetail(
    BuildContext context,
    WidgetRef ref,
    CanvasFeatureSnapshot feature,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFF8FAFC),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _FeatureDetailSheet(feature: feature, ref: ref),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty state
// ---------------------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(
              'No features yet',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: Colors.grey.shade500),
            ),
            const SizedBox(height: 8),
            Text(
              'Draw shapes on the Layout tab to see them listed here.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Colors.grey.shade400),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Feature row
// ---------------------------------------------------------------------------

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.feature, required this.onTap});

  final CanvasFeatureSnapshot feature;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name =
        feature.properties['name']?.isNotEmpty == true
            ? feature.properties['name']!
            : feature.toolLabel;

    final subtitle = _buildSubtitle();

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: _PreviewThumbnail(feature: feature, size: 56),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(feature.toolIcon, size: 20, color: feature.outlineColor),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 20, color: Color(0xFFB0B8C8)),
        ],
      ),
      onTap: onTap,
    );
  }

  String _buildSubtitle() {
    final geom = _geometryLabel(feature.geometryType);
    final pts = feature.points.length;
    final extra = _extraInfo();
    return extra.isEmpty ? '$geom · $pts pts' : '$geom · $pts pts · $extra';
  }

  String _geometryLabel(String type) {
    return switch (type) {
      'polygon' => 'Polygon',
      'polyline' => 'Polyline',
      'point' => 'Point',
      _ => type,
    };
  }

  String _extraInfo() {
    switch (feature.toolKey) {
      case 'plant':
        final kind = feature.properties['plantKind'];
        if (kind != null && kind.isNotEmpty) return kind;
      case 'building':
        final h = feature.properties['heightValue'];
        final u = feature.properties['heightUnit'] ?? 'ft';
        if (h != null && h.isNotEmpty) return '$h $u';
      case 'fence':
        final t = feature.properties['fenceType'];
        if (t != null && t.isNotEmpty) return t;
      case 'irrigation':
        final t = feature.properties['irrigationType'];
        if (t != null && t.isNotEmpty) return t;
      case 'soil':
        final t = feature.properties['soilType'];
        if (t != null && t.isNotEmpty) return t;
    }
    return '';
  }
}

// ---------------------------------------------------------------------------
// Small thumbnail preview
// ---------------------------------------------------------------------------

class _PreviewThumbnail extends StatelessWidget {
  const _PreviewThumbnail({required this.feature, required this.size});

  final CanvasFeatureSnapshot feature;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFDDE3ED)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: CustomPaint(
          painter: _FeaturePreviewPainter(feature: feature),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview painter — renders the feature geometry scaled to fit a box
// ---------------------------------------------------------------------------

class _FeaturePreviewPainter extends CustomPainter {
  const _FeaturePreviewPainter({required this.feature});

  final CanvasFeatureSnapshot feature;

  @override
  void paint(Canvas canvas, Size size) {
    final points = feature.points;
    const padding = 8.0;

    if (feature.geometryType == 'point') {
      final cx = size.width / 2;
      final cy = size.height / 2;
      canvas.drawCircle(
        Offset(cx, cy),
        size.width * 0.2,
        Paint()..color = feature.outlineColor,
      );
      canvas.drawCircle(
        Offset(cx, cy),
        size.width * 0.1,
        Paint()..color = Colors.white,
      );
      return;
    }

    if (points.length < 2) return;

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    final latRange = maxLat - minLat;
    final lngRange = maxLng - minLng;
    final drawW = size.width - padding * 2;
    final drawH = size.height - padding * 2;

    Offset toCanvas(ll.LatLng p) {
      if (latRange == 0 && lngRange == 0) {
        return Offset(size.width / 2, size.height / 2);
      }
      final scale = latRange == 0
          ? drawW / lngRange
          : lngRange == 0
              ? drawH / latRange
              : math.min(drawW / lngRange, drawH / latRange);
      final x = padding +
          (p.longitude - minLng) * scale +
          (drawW - lngRange * scale) / 2;
      final y = padding +
          (maxLat - p.latitude) * scale +
          (drawH - latRange * scale) / 2;
      return Offset(x, y);
    }

    final offsets = points.map(toCanvas).toList();

    if (feature.geometryType == 'polygon') {
      final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (final o in offsets.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      path.close();

      canvas.drawPath(
        path,
        Paint()..color = feature.fillColor.withValues(alpha: 0.25),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = feature.outlineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.min(feature.outlineWidth * 0.35, 3.0)
          ..strokeJoin = StrokeJoin.round,
      );
    } else {
      final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (final o in offsets.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = feature.outlineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FeaturePreviewPainter old) =>
      old.feature.id != feature.id;
}

// ---------------------------------------------------------------------------
// Detail / edit bottom sheet
// ---------------------------------------------------------------------------

class _FeatureDetailSheet extends StatefulWidget {
  const _FeatureDetailSheet({required this.feature, required this.ref});

  final CanvasFeatureSnapshot feature;
  final WidgetRef ref;

  @override
  State<_FeatureDetailSheet> createState() => _FeatureDetailSheetState();
}

class _FeatureDetailSheetState extends State<_FeatureDetailSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _typeCtrl;
  late final TextEditingController _plantKindCtrl;
  late String _heightUnit;

  @override
  void initState() {
    super.initState();
    final p = widget.feature.properties;
    _nameCtrl = TextEditingController(
      text: p['name']?.isNotEmpty == true ? p['name']! : widget.feature.toolLabel,
    );
    _heightCtrl = TextEditingController(text: p['heightValue'] ?? '');
    _typeCtrl = TextEditingController(
      text: p['fenceType'] ?? p['irrigationType'] ?? p['soilType'] ?? '',
    );
    _plantKindCtrl = TextEditingController(text: p['plantKind'] ?? '');
    _heightUnit = p['heightUnit'] ?? 'ft';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _heightCtrl.dispose();
    _typeCtrl.dispose();
    _plantKindCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context);
    final feature = widget.feature;

    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: insets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large preview
          Container(
            height: 200,
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFDDE3ED)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: CustomPaint(
                painter: _FeaturePreviewPainter(feature: feature),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Tool label chip + stats row
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: feature.fillColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              feature.toolIcon,
                              size: 14,
                              color: feature.outlineColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              feature.toolLabel,
                              style: TextStyle(
                                color: feature.outlineColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _statsLine(feature),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF667085),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 14),

                // Editable fields
                _field(_nameCtrl, 'Name'),

                if (feature.toolKey == 'building') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _field(_heightCtrl, 'Height')),
                      const SizedBox(width: 10),
                      Expanded(child: _unitDropdown()),
                    ],
                  ),
                ],

                if (feature.toolKey == 'fence') ...[
                  const SizedBox(height: 10),
                  _field(_typeCtrl, 'Fence Type'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _field(_heightCtrl, 'Height')),
                      const SizedBox(width: 10),
                      Expanded(child: _unitDropdown()),
                    ],
                  ),
                ],

                if (feature.toolKey == 'irrigation') ...[
                  const SizedBox(height: 10),
                  _field(_typeCtrl, 'Irrigation Type'),
                ],

                if (feature.toolKey == 'soil') ...[
                  const SizedBox(height: 10),
                  _field(_typeCtrl, 'Soil Type'),
                ],

                if (feature.toolKey == 'plant') ...[
                  const SizedBox(height: 10),
                  _field(_plantKindCtrl, 'Plant Kind'),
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
                        onPressed: _save,
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statsLine(CanvasFeatureSnapshot feature) {
    final geom = switch (feature.geometryType) {
      'polygon' => 'Polygon',
      'polyline' => 'Polyline',
      'point' => 'Point',
      _ => feature.geometryType,
    };
    final pts = feature.points.length;
    if (feature.geometryType == 'polygon' && pts >= 3) {
      final area = _approxAreaM2(feature.points);
      return '$geom · $pts pts · ${_fmtArea(area)}';
    } else if (feature.geometryType == 'polyline' && pts >= 2) {
      final len = _approxLengthM(feature.points);
      return '$geom · $pts pts · ${_fmtLength(len)}';
    }
    return '$geom · $pts pts';
  }

  double _approxAreaM2(List<ll.LatLng> pts) {
    // Shoelace in lat/lng degrees, then convert to m²
    var area = 0.0;
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      area += pts[i].longitude * pts[j].latitude;
      area -= pts[j].longitude * pts[i].latitude;
    }
    final avgLat = pts.map((p) => p.latitude).reduce((a, b) => a + b) / n;
    final metersPerDegLat = 111000.0;
    final metersPerDegLng = 111000.0 * math.cos(avgLat * math.pi / 180);
    return (area.abs() / 2) * metersPerDegLat * metersPerDegLng;
  }

  double _approxLengthM(List<ll.LatLng> pts) {
    const dist = ll.Distance();
    var total = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      total += dist.as(ll.LengthUnit.Meter, pts[i], pts[i + 1]);
    }
    return total;
  }

  String _fmtArea(double m2) {
    const toFt2 = 10.7639;
    const toAcres = 0.000247105;
    final acres = m2 * toAcres;
    if (acres >= 0.1) return '${acres.toStringAsFixed(2)} acres';
    return '${(m2 * toFt2).toStringAsFixed(0)} sq ft';
  }

  String _fmtLength(double m) {
    final ft = m * 3.28084;
    if (ft >= 1000) return '${ft.round()} ft';
    return '${ft.toStringAsFixed(1)} ft';
  }

  Widget _field(TextEditingController ctrl, String label) {
    return TextField(
      controller: ctrl,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        labelStyle: const TextStyle(color: Color(0xFF667085)),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7E2)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7E2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF3B82F6)),
        ),
      ),
    );
  }

  Widget _unitDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _heightUnit,
      dropdownColor: Colors.white,
      decoration: InputDecoration(
        isDense: true,
        labelText: 'Unit',
        labelStyle: const TextStyle(color: Color(0xFF667085)),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7E2)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7E2)),
        ),
      ),
      items: const [
        DropdownMenuItem(value: 'ft', child: Text('ft')),
        DropdownMenuItem(value: 'm', child: Text('m')),
        DropdownMenuItem(value: 'stories', child: Text('stories')),
      ],
      onChanged: (v) {
        if (v != null) setState(() => _heightUnit = v);
      },
    );
  }

  void _save() {
    final feature = widget.feature;
    final props = Map<String, String>.from(feature.properties);

    final nameText = _nameCtrl.text.trim();
    props['name'] = nameText.isEmpty ? feature.toolLabel : nameText;

    switch (feature.toolKey) {
      case 'building':
        props['heightValue'] = _heightCtrl.text.trim();
        props['heightUnit'] = _heightUnit;
      case 'fence':
        props['fenceType'] = _typeCtrl.text.trim();
        props['heightValue'] = _heightCtrl.text.trim();
        props['heightUnit'] = _heightUnit;
      case 'irrigation':
        props['irrigationType'] = _typeCtrl.text.trim();
      case 'soil':
        props['soilType'] = _typeCtrl.text.trim();
      case 'plant':
        final kind = _plantKindCtrl.text.trim();
        props['plantKind'] = kind;
        if (kind.isNotEmpty) props['name'] = kind;
    }

    widget.ref.read(canvasStateProvider.notifier).updateFeatureProperties(
          feature.id,
          props,
        );

    if (mounted) Navigator.of(context).pop();
  }
}
