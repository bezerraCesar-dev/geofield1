import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/geo_calculation_service.dart';

export '../../services/geo_calculation_service.dart'
    show
        MeasurementResult,
        calculateArea,
        calculateCenter,
        calculateDistance,
        calculatePerimeter,
        measurePolygon,
        squareMetersToHectares;

// As funções com Offset permanecem apenas para compatibilidade com a tela
// histórica e com testes antigos. As telas ativas usam diretamente
// `geo_calculation_service.dart`.

/// Área do polígono por Shoelace/Gauss (legado, sem unidade física).
double polygonArea(List<Offset> points) {
  if (points.length < 3) return 0;
  double sum = 0;
  for (int i = 0; i < points.length; i++) {
    final Offset current = points[i];
    final Offset next = points[(i + 1) % points.length];
    sum += current.dx * next.dy - next.dx * current.dy;
  }
  return (sum / 2).abs();
}

/// Soma das distâncias euclidianas (legado, sem unidade física).
double polygonPerimeter(List<Offset> points) {
  if (points.length < 2) return 0;
  if (points.length == 2) return (points[1] - points[0]).distance;
  double total = 0;
  for (int i = 0; i < points.length; i++) {
    total += (points[(i + 1) % points.length] - points[i]).distance;
  }
  return total;
}

/// Wrapper mantido para os testes históricos; usa o serviço geodésico.
double geodesicDistanceMeters(LatLng a, LatLng b) => calculateDistance(a, b);

/// Wrapper mantido para os testes históricos; usa o serviço geodésico.
double geodesicPerimeterMeters(List<LatLng> points) =>
    calculatePerimeter(points);

/// Wrapper mantido para os testes históricos; usa o serviço geodésico.
double sphericalAreaSquareMeters(List<LatLng> points) => calculateArea(points);
