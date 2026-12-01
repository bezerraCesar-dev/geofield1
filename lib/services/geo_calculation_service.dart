import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Cálculos geodésicos em WGS84, equivalentes ao `SphericalUtil`.
///
/// `maps_toolkit2` foi vetado: exige `latlong2 ^0.8.1` e SDK < 3, incompatíveis
/// com a stack fixa. A fórmula já usada pelo app ficou centralizada aqui.

/// Ponto em CRS métrico, usado só no cálculo planar.
class PlanarPoint {
  const PlanarPoint({required this.x, required this.y});

  final double x;
  final double y;
}

/// Distância geodésica em metros entre duas coordenadas WGS84.
double calculateDistance(LatLng a, LatLng b) {
  const Distance distance = Distance(roundResult: false);
  final double meters = distance.distance(a, b);
  if (meters.isNaN || meters.isInfinite) return 0;
  return meters;
}

/// Perímetro em metros: com 2 pontos mede a distância; com 3+ fecha o polígono.
double calculatePerimeter(List<LatLng> points) {
  if (points.length < 2) return 0;
  double total = 0;
  final int segments = points.length == 2 ? 1 : points.length;
  for (int i = 0; i < segments; i++) {
    total += calculateDistance(points[i], points[(i + 1) % points.length]);
  }
  return total;
}

/// Área esférica em m² (Chamberlain & Duquette):
/// `A = |Σ (λ₂ - λ₁) · (2 + sin φ₁ + sin φ₂)| · R² / 2`.
double calculateArea(List<LatLng> points) {
  if (points.length < 3) return 0;

  double sum = 0;
  for (int i = 0; i < points.length; i++) {
    final LatLng current = points[i];
    final LatLng next = points[(i + 1) % points.length];
    final double deltaLongitude = degToRadian(
      next.longitude - current.longitude,
    );
    sum +=
        deltaLongitude *
        (2 + math.sin(current.latitudeInRad) + math.sin(next.latitudeInRad));
  }

  final double area = (sum * earthRadius * earthRadius / 2).abs();
  return area.isFinite ? area : 0;
}

/// Distância planar em metros entre dois pontos projetados em um CRS métrico.
double calculatePlanarDistance(PlanarPoint a, PlanarPoint b) {
  final double dx = b.x - a.x;
  final double dy = b.y - a.y;
  final double result = math.sqrt(dx * dx + dy * dy);
  return result.isFinite ? result : 0;
}

/// Perímetro planar em metros de uma polilinha/polígono projetado.
double calculatePlanarPerimeter(List<PlanarPoint> points) {
  if (points.length < 2) return 0;
  double total = 0;
  final int segments = points.length == 2 ? 1 : points.length;
  for (int i = 0; i < segments; i++) {
    total += calculatePlanarDistance(
      points[i],
      points[(i + 1) % points.length],
    );
  }
  return total;
}

/// Área planar em m² por Shoelace; nunca com graus. O CRS gravado em cada ponto
/// define se este método ou o geodésico é usado.
double calculatePlanarArea(List<PlanarPoint> points) {
  if (points.length < 3) return 0;
  double sum = 0;
  for (int i = 0; i < points.length; i++) {
    final PlanarPoint current = points[i];
    final PlanarPoint next = points[(i + 1) % points.length];
    sum += current.x * next.y - next.x * current.y;
  }
  final double area = (sum / 2).abs();
  return area.isFinite ? area : 0;
}

/// Média aritmética dos pontos: basta para enquadrar o mapa sem novas dependências.
LatLng calculateCenter(List<LatLng> points) {
  if (points.isEmpty) return const LatLng(0, 0);
  double latitude = 0;
  double longitude = 0;
  for (final LatLng point in points) {
    latitude += point.latitude;
    longitude += point.longitude;
  }
  return LatLng(latitude / points.length, longitude / points.length);
}

/// Área em hectares (1 ha = 10.000 m²).
double squareMetersToHectares(double squareMeters) => squareMeters / 10000;

/// Método usado para obter área e perímetro.
enum MeasurementMethod { geodesic, planar }

extension MeasurementMethodLabel on MeasurementMethod {
  String get label => switch (this) {
    MeasurementMethod.geodesic => 'Geodésico (WGS84)',
    MeasurementMethod.planar => 'Planar (CRS projetado em metros)',
  };
}

/// Aviso sobre a geometria ou a origem dos pontos usados no cálculo.
class MeasurementIssue {
  const MeasurementIssue({required this.code, required this.message});

  final String code;
  final String message;
}

/// Resultado consolidado para os detalhes e o mapa do levantamento.
class MeasurementResult {
  const MeasurementResult({
    required this.areaSquareMeters,
    required this.perimeterMeters,
    this.method = MeasurementMethod.geodesic,
    this.issues = const <MeasurementIssue>[],
  });

  final double areaSquareMeters;
  final double perimeterMeters;
  final MeasurementMethod method;
  final List<MeasurementIssue> issues;

  double get areaHectares => squareMetersToHectares(areaSquareMeters);
}

/// Calcula área e perímetro de uma lista de pontos na ordem informada.
MeasurementResult measurePolygon(List<LatLng> points) {
  return MeasurementResult(
    areaSquareMeters: calculateArea(points),
    perimeterMeters: calculatePerimeter(points),
  );
}
