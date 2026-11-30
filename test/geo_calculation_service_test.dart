import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:geofield/services/geo_calculation_service.dart';

void main() {
  group('geo_calculation_service', () {
    const List<LatLng> square = <LatLng>[
      LatLng(0, 0),
      LatLng(0, 1),
      LatLng(1, 1),
      LatLng(1, 0),
    ];

    test('distância de 1 grau no equador é cerca de 111,3 km', () {
      expect(
        calculateDistance(const LatLng(0, 0), const LatLng(0, 1)),
        closeTo(111319.49, 5),
      );
    });

    test('área de um grau por um grau perto do equador é cerca de 12.300 km²',
        () {
      expect(calculateArea(square), closeTo(1.23e10, 1.23e8));
      expect(squareMetersToHectares(10000), 1);
    });

    test('perímetro do quadrado fecha o polígono', () {
      // latlong2 usa Vincenty: no elipsoide, 1° de latitude e 1° de longitude
      // não têm o mesmo comprimento. Por isso somamos os quatro lados reais.
      final double expected = square.asMap().entries.fold<double>(
            0,
            (double total, MapEntry<int, LatLng> entry) =>
                total +
                calculateDistance(
                  entry.value,
                  square[(entry.key + 1) % square.length],
                ),
          );
      expect(calculatePerimeter(square), closeTo(expected, 0.001));
    });

    test('menos de três pontos não produz área', () {
      expect(calculateArea(const <LatLng>[LatLng(0, 0), LatLng(0, 1)]), 0);
      expect(calculateArea(const <LatLng>[]), 0);
    });

    test('com dois pontos o perímetro é a distância entre eles', () {
      final List<LatLng> line = const <LatLng>[LatLng(0, 0), LatLng(0, 1)];
      expect(
        calculatePerimeter(line),
        closeTo(calculateDistance(line[0], line[1]), 0.001),
      );
    });

    test('centro é a média das coordenadas e vazio é (0, 0)', () {
      expect(calculateCenter(square), const LatLng(0.5, 0.5));
      expect(calculateCenter(const <LatLng>[]), const LatLng(0, 0));
    });

    test('measurePolygon usa os mesmos cálculos do serviço', () {
      final MeasurementResult result = measurePolygon(square);
      expect(result.areaSquareMeters, closeTo(calculateArea(square), 0.001));
      expect(
        result.perimeterMeters,
        closeTo(calculatePerimeter(square), 0.001),
      );
      expect(result.areaHectares, squareMetersToHectares(result.areaSquareMeters));
    });
  });
}
