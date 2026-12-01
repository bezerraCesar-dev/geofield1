import 'package:latlong2/latlong.dart';

import '../models/point.dart';
import 'geo_calculation_service.dart';
import 'import/crs_catalog.dart';

/// Escolhe o método de cálculo compatível com a origem dos pontos.
///
/// Planar somente quando todos os pontos vêm do mesmo CRS projetado métrico.
/// Caso contrário, usa o cálculo geodésico sobre as coordenadas WGS84 já
/// convertidas e sinaliza a limitação; nunca aplica Shoelace diretamente em
/// graus nem mistura bases sem aviso.
class SurveyMeasurementService {
  const SurveyMeasurementService();

  MeasurementResult measure(List<SurveyPoint> points) {
    final List<SurveyPoint> ordered = <SurveyPoint>[...points]
      ..sort(
        (SurveyPoint a, SurveyPoint b) {
          final int sequence = a.sequence.compareTo(b.sequence);
          if (sequence != 0) return sequence;
          final int captured = a.capturedAt.compareTo(b.capturedAt);
          if (captured != 0) return captured;
          return a.createdAt.compareTo(b.createdAt);
        },
      );
    final List<MeasurementIssue> issues = <MeasurementIssue>[];
    if (ordered.isEmpty) {
      return MeasurementResult(
        areaSquareMeters: 0,
        perimeterMeters: 0,
        issues: issues,
      );
    }

    final Set<String> crsCodes = <String>{};
    for (final SurveyPoint point in ordered) {
      final String? crs = point.sourceCrs;
      if (crs != null && crs.isNotEmpty) crsCodes.add(crs.toUpperCase());
    }
    if (crsCodes.length > 1) {
      issues.add(
        const MeasurementIssue(
          code: 'mixed_crs',
          message:
              'Há pontos de CRS diferentes; o cálculo planar foi desativado e o método geodésico foi usado.',
        ),
      );
    }

    final bool everyPointProjected = ordered.every(
      (SurveyPoint point) =>
          point.originalEasting != null &&
          point.originalNorthing != null &&
          point.sourceCrs != null &&
          (CrsCatalog.find(point.sourceCrs!)?.isProjected ?? false),
    );
    final bool hasPartialProjectedData = ordered.any(
      (SurveyPoint point) =>
          point.originalEasting != null || point.originalNorthing != null,
    );
    if (hasPartialProjectedData && !everyPointProjected) {
      issues.add(
        const MeasurementIssue(
          code: 'mixed_origin',
          message:
              'O levantamento mistura pontos importados e pontos de GPS/manuais; o cálculo geodésico foi usado.',
        ),
      );
    }

    if (everyPointProjected && crsCodes.length == 1) {
      return _measurePlanar(ordered, issues);
    }
    return _measureGeodesic(ordered, issues);
  }

  MeasurementResult _measurePlanar(
    List<SurveyPoint> points,
    List<MeasurementIssue> issues,
  ) {
    final List<PlanarPoint> vertices = <PlanarPoint>[
      for (final SurveyPoint point in points)
        PlanarPoint(x: point.originalEasting!, y: point.originalNorthing!),
    ];
    final bool hasClosingVertex = _hasClosingVertex(
      vertices,
      (a, b) => (a.x - b.x).abs() < 1e-6 && (a.y - b.y).abs() < 1e-6,
    );
    if (hasClosingVertex) vertices.removeLast();
    _addGeometryIssues(
      <({double x, double y})>[
        for (final PlanarPoint point in vertices)
          (x: point.x, y: point.y),
      ],
      hasClosingVertex,
      issues,
    );

    return MeasurementResult(
      areaSquareMeters: calculatePlanarArea(vertices),
      perimeterMeters: calculatePlanarPerimeter(vertices),
      method: MeasurementMethod.planar,
      issues: List<MeasurementIssue>.unmodifiable(issues),
    );
  }

  MeasurementResult _measureGeodesic(
    List<SurveyPoint> points,
    List<MeasurementIssue> issues,
  ) {
    final List<PlanarPoint> latLngs = <PlanarPoint>[
      for (final SurveyPoint point in points)
        PlanarPoint(x: point.longitude, y: point.latitude),
    ];
    final bool hasClosingVertex = _hasClosingVertex(
      latLngs,
      (a, b) => (a.x - b.x).abs() < 1e-9 && (a.y - b.y).abs() < 1e-9,
    );
    if (hasClosingVertex) latLngs.removeLast();
    _addGeometryIssues(
      <({double x, double y})>[
        for (final PlanarPoint point in latLngs)
          (x: point.x, y: point.y),
      ],
      hasClosingVertex,
      issues,
    );

    return MeasurementResult(
      areaSquareMeters: calculateArea(
        latLngs
            .map((PlanarPoint point) => LatLng(point.y, point.x))
            .toList(growable: false),
      ),
      perimeterMeters: calculatePerimeter(
        latLngs
            .map((PlanarPoint point) => LatLng(point.y, point.x))
            .toList(growable: false),
      ),
      method: MeasurementMethod.geodesic,
      issues: List<MeasurementIssue>.unmodifiable(issues),
    );
  }

  bool _hasClosingVertex<T>(
    List<T> vertices,
    bool Function(T a, T b) same,
  ) {
    if (vertices.length < 4) return false;
    return same(vertices.first, vertices.last);
  }

  void _addGeometryIssues(
    List<({double x, double y})> vertices,
    bool hasClosingVertex,
    List<MeasurementIssue> issues,
  ) {
    if (hasClosingVertex) {
      issues.add(
        const MeasurementIssue(
          code: 'closing_vertex',
          message: 'O último vértice repete o primeiro e não foi contado duas vezes.',
        ),
      );
    }
    final Set<String> distinct = <String>{
      for (final ({double x, double y}) vertex in vertices)
        '${vertex.x.toStringAsFixed(9)};${vertex.y.toStringAsFixed(9)}',
    };
    if (distinct.length < 3) {
      issues.add(
        const MeasurementIssue(
          code: 'insufficient_vertices',
          message: 'São necessários pelo menos três vértices distintos para calcular área.',
        ),
      );
    }
    if (vertices.length >= 4 && hasSelfIntersection(vertices)) {
      issues.add(
        const MeasurementIssue(
          code: 'self_intersection',
          message: 'O polígono se autointercepta; confira a ordem dos vértices.',
        ),
      );
    }
  }

  /// Detecta interseção entre segmentos não adjacentes de um polígono.
  bool hasSelfIntersection(List<({double x, double y})> vertices) {
    final int count = vertices.length;
    if (count < 4) return false;
    for (int i = 0; i < count; i++) {
      final ({double x, double y}) a1 = vertices[i];
      final ({double x, double y}) a2 = vertices[(i + 1) % count];
      for (int j = i + 2; j < count; j++) {
        if (i == 0 && j == count - 1) continue;
        final ({double x, double y}) b1 = vertices[j];
        final ({double x, double y}) b2 = vertices[(j + 1) % count];
        if (_segmentsIntersect(a1, a2, b1, b2)) return true;
      }
    }
    return false;
  }

  bool _segmentsIntersect(
    ({double x, double y}) a1,
    ({double x, double y}) a2,
    ({double x, double y}) b1,
    ({double x, double y}) b2,
  ) {
    final double d1 = _orientation(a1, a2, b1);
    final double d2 = _orientation(a1, a2, b2);
    final double d3 = _orientation(b1, b2, a1);
    final double d4 = _orientation(b1, b2, a2);
    const double epsilon = 1e-9;
    if (((d1 > epsilon && d2 < -epsilon) ||
            (d1 < -epsilon && d2 > epsilon)) &&
        ((d3 > epsilon && d4 < -epsilon) ||
            (d3 < -epsilon && d4 > epsilon))) {
      return true;
    }
    if (d1.abs() <= epsilon && _onSegment(a1, a2, b1)) return true;
    if (d2.abs() <= epsilon && _onSegment(a1, a2, b2)) return true;
    if (d3.abs() <= epsilon && _onSegment(b1, b2, a1)) return true;
    if (d4.abs() <= epsilon && _onSegment(b1, b2, a2)) return true;
    return false;
  }

  double _orientation(
    ({double x, double y}) a,
    ({double x, double y}) b,
    ({double x, double y}) c,
  ) =>
      (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);

  bool _onSegment(
    ({double x, double y}) a,
    ({double x, double y}) b,
    ({double x, double y}) p,
  ) {
    final double minX = a.x < b.x ? a.x : b.x;
    final double maxX = a.x > b.x ? a.x : b.x;
    final double minY = a.y < b.y ? a.y : b.y;
    final double maxY = a.y > b.y ? a.y : b.y;
    return p.x >= minX - 1e-9 &&
        p.x <= maxX + 1e-9 &&
        p.y >= minY - 1e-9 &&
        p.y <= maxY + 1e-9;
  }
}
