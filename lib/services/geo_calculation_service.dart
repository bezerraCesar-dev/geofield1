import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Cálculos geodésicos sobre coordenadas WGS84.
///
/// Equivale ao `SphericalUtil` do android-maps-utils. Não usamos o pacote
/// `maps_toolkit2` porque todas as versões publicadas exigem `latlong2 ^0.8.1`
/// e SDK `< 3.0.0`, incompatíveis com a stack fixa (`latlong2 ^0.10.1` /
/// Dart 3.14). A fórmula/esfericidade abaixo já era usada pelo app e foi
/// centralizada aqui para ser reutilizada pelas telas.

/// Distância geodésica em metros entre duas coordenadas WGS84.
double calculateDistance(LatLng a, LatLng b) {
  const Distance distance = Distance(roundResult: false);
  final double meters = distance.distance(a, b);
  if (meters.isNaN || meters.isInfinite) return 0;
  return meters;
}

/// Perímetro em metros da polilinha informada.
///
/// Com 2 pontos é a distância entre eles; com 3 ou mais o polígono é fechado
/// (último → primeiro), que é o perímetro que o GeoField precisa medir.
double calculatePerimeter(List<LatLng> points) {
  if (points.length < 2) return 0;
  double total = 0;
  final int segments = points.length == 2 ? 1 : points.length;
  for (int i = 0; i < segments; i++) {
    total += calculateDistance(points[i], points[(i + 1) % points.length]);
  }
  return total;
}

/// Área esférica em m² pela fórmula de Chamberlain & Duquette:
/// `A = |Σ (λ₂ - λ₁) · (2 + sin φ₁ + sin φ₂)| · R² / 2`.
///
/// Retorna 0 com menos de 3 pontos.
double calculateArea(List<LatLng> points) {
  if (points.length < 3) return 0;

  double sum = 0;
  for (int i = 0; i < points.length; i++) {
    final LatLng current = points[i];
    final LatLng next = points[(i + 1) % points.length];
    final double deltaLongitude =
        degToRadian(next.longitude - current.longitude);
    sum += deltaLongitude *
        (2 +
            math.sin(current.latitudeInRad) +
            math.sin(next.latitudeInRad));
  }

  final double area = (sum * earthRadius * earthRadius / 2).abs();
  return area.isFinite ? area : 0;
}

/// Centro simples dos pontos, usado para enquadrar o mapa de visualização.
///
/// Para levantamentos pequenos a média aritmética é suficiente e evita
/// dependências extras de enquadramento geodésico.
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

/// Resultado consolidado para as telas de medição e detalhes.
class MeasurementResult {
  const MeasurementResult({
    required this.areaSquareMeters,
    required this.perimeterMeters,
  });

  final double areaSquareMeters;
  final double perimeterMeters;

  double get areaHectares => squareMetersToHectares(areaSquareMeters);
}

/// Calcula área e perímetro de uma lista de pontos na ordem informada.
MeasurementResult measurePolygon(List<LatLng> points) {
  return MeasurementResult(
    areaSquareMeters: calculateArea(points),
    perimeterMeters: calculatePerimeter(points),
  );
}
