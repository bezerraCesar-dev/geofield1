import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:geofield/services/geo_calculation_service.dart';

void main() {
  group('cálculos geodésicos com latlong2', () {
    test('1 grau de longitude no equador mede cerca de 111,3 km', () {
      final double distance = calculateDistance(
        const LatLng(0, 0),
        const LatLng(0, 1),
      );

      // latlong2 usa raio esférico de 6.371 km: 1° = 111.319,49 m.
      expect(distance, closeTo(111319.49, 5));
    });

    test('com dois pontos o perímetro é a distância entre eles', () {
      final List<LatLng> line = const <LatLng>[
        LatLng(0, 0),
        LatLng(0, 1),
      ];

      expect(
        calculatePerimeter(line),
        closeTo(calculateDistance(line[0], line[1]), 0.001),
      );
    });

    test('com três pontos o polígono é fechado', () {
      final List<LatLng> triangle = const <LatLng>[
        LatLng(0, 0),
        LatLng(0, 1),
        LatLng(1, 0),
      ];

      final double expected = calculateDistance(triangle[0], triangle[1]) +
          calculateDistance(triangle[1], triangle[2]) +
          calculateDistance(triangle[2], triangle[0]);

      expect(calculatePerimeter(triangle), closeTo(expected, 0.001));
    });

    test('área de 1 grau por 1 grau perto do equador é cerca de 12.300 km²', () {
      final List<LatLng> square = const <LatLng>[
        LatLng(0, 0),
        LatLng(0, 1),
        LatLng(1, 1),
        LatLng(1, 0),
      ];

      // 1,23 × 10^10 m² = 12.300 km². Tolerância de 1% absorve a diferença
      // entre o raio esférico usado e o elipsoide WGS84.
      expect(
        calculateArea(square),
        closeTo(1.23e10, 1.23e8),
      );
    });

    test('menos de três pontos não produz área', () {
      expect(
        calculateArea(const <LatLng>[LatLng(0, 0), LatLng(0, 1)]),
        0,
      );
      expect(calculateArea(const <LatLng>[]), 0);
    });

    test('hectares e resultado consolidado usam a mesma base', () {
      final MeasurementResult result = measurePolygon(const <LatLng>[
        LatLng(0, 0),
        LatLng(0, 1),
        LatLng(1, 1),
        LatLng(1, 0),
      ]);

      expect(result.areaHectares, squareMetersToHectares(result.areaSquareMeters));
      expect(
        result.perimeterMeters,
        closeTo(calculatePerimeter(const <LatLng>[
          LatLng(0, 0),
          LatLng(0, 1),
          LatLng(1, 1),
          LatLng(1, 0),
        ]), 0.001),
      );
    });
  });
}
