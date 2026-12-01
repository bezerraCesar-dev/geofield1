import 'package:flutter_test/flutter_test.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/services/geo_calculation_service.dart';
import 'package:geofield/services/survey_measurement_service.dart';

SurveyPoint _point({
  required int sequence,
  required double latitude,
  required double longitude,
  String source = PointSource.imported,
  double? easting,
  double? northing,
  String? crs,
  DateTime? capturedAt,
}) {
  return SurveyPoint(
    id: 'p-$sequence-${latitude.toStringAsFixed(6)}',
    userId: null,
    surveyId: 'lev-1',
    latitude: latitude,
    longitude: longitude,
    accuracy: null,
    source: source,
    capturedAt: capturedAt ?? DateTime.utc(2026, 1, 1, 12, sequence),
    createdAt: DateTime.utc(2026, 1, 1, 12, sequence),
    updatedAt: DateTime.utc(2026, 1, 1, 12, sequence),
    deleted: false,
    sequence: sequence,
    originalEasting: easting,
    originalNorthing: northing,
    sourceCrs: crs,
  );
}

List<SurveyPoint> _square() => <SurveyPoint>[
      _point(
        sequence: 1,
        latitude: 0,
        longitude: 0,
        easting: 500000,
        northing: 10000000,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 2,
        latitude: 0,
        longitude: 0.0009,
        easting: 500100,
        northing: 10000000,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 3,
        latitude: 0.0009,
        longitude: 0.0009,
        easting: 500100,
        northing: 10000100,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 4,
        latitude: 0.0009,
        longitude: 0,
        easting: 500000,
        northing: 10000100,
        crs: 'EPSG:32725',
      ),
    ];

void main() {
  const SurveyMeasurementService service = SurveyMeasurementService();

  test('quadrado em UTM usa cálculo planar e área/perímetro exatos', () {
    final MeasurementResult result = service.measure(_square());

    expect(result.method, MeasurementMethod.planar);
    expect(result.areaSquareMeters, closeTo(10000, 1e-6));
    expect(result.perimeterMeters, closeTo(400, 1e-6));
    expect(result.areaHectares, closeTo(1, 1e-9));
    expect(result.issues, isEmpty);
  });

  test('sequence define a ordem mesmo quando a lista chega embaralhada', () {
    final List<SurveyPoint> points = _square().reversed.toList();
    final MeasurementResult result = service.measure(points);

    expect(result.method, MeasurementMethod.planar);
    expect(result.areaSquareMeters, closeTo(10000, 1e-6));
    expect(result.perimeterMeters, closeTo(400, 1e-6));
  });

  test('vértice de fechamento é ignorado uma única vez e avisado', () {
    final List<SurveyPoint> points = <SurveyPoint>[
      ..._square(),
      _point(
        sequence: 5,
        latitude: 0,
        longitude: 0,
        easting: 500000,
        northing: 10000000,
        crs: 'EPSG:32725',
      ),
    ];

    final MeasurementResult result = service.measure(points);

    expect(result.method, MeasurementMethod.planar);
    expect(result.areaSquareMeters, closeTo(10000, 1e-6));
    expect(result.perimeterMeters, closeTo(400, 1e-6));
    expect(
      result.issues.map((issue) => issue.code),
      contains('closing_vertex'),
    );
  });

  test('mistura de origem projeta cai para geodésico com aviso', () {
    final List<SurveyPoint> points = <SurveyPoint>[
      ..._square(),
      _point(
        sequence: 5,
        latitude: 0.00045,
        longitude: 0.00045,
        source: PointSource.manual,
      ),
    ];

    final MeasurementResult result = service.measure(points);

    expect(result.method, MeasurementMethod.geodesic);
    expect(
      result.issues.map((issue) => issue.code),
      contains('mixed_origin'),
    );
  });

  test('CRS diferentes caem para geodésico com aviso', () {
    final List<SurveyPoint> points = _square()
      ..[2] = _point(
        sequence: 3,
        latitude: 0.0009,
        longitude: 0.0009,
        easting: 500100,
        northing: 10000100,
        crs: 'EPSG:32724',
      );

    final MeasurementResult result = service.measure(points);

    expect(result.method, MeasurementMethod.geodesic);
    expect(
      result.issues.map((issue) => issue.code),
      contains('mixed_crs'),
    );
  });

  test('pontos geográficos usam geodésico e não Shoelace em graus', () {
    final List<SurveyPoint> points = <SurveyPoint>[
      _point(
        sequence: 1,
        latitude: -8.05,
        longitude: -34.90,
        source: PointSource.manual,
      ),
      _point(
        sequence: 2,
        latitude: -8.05,
        longitude: -34.91,
        source: PointSource.manual,
      ),
      _point(
        sequence: 3,
        latitude: -8.06,
        longitude: -34.91,
        source: PointSource.manual,
      ),
    ];

    final MeasurementResult result = service.measure(points);

    expect(result.method, MeasurementMethod.geodesic);
    expect(result.areaSquareMeters, greaterThan(0));
    // Shoelace em graus daria 5e-6; o resultado geodésico é da ordem de 1e4 m².
    expect(result.areaSquareMeters, greaterThan(1000));
  });

  test('polígono autointerceptado e vértices insuficientes são avisados', () {
    final List<SurveyPoint> bowTie = <SurveyPoint>[
      _point(
        sequence: 1,
        latitude: 0,
        longitude: 0,
        easting: 0,
        northing: 0,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 2,
        latitude: 0,
        longitude: 1,
        easting: 100,
        northing: 100,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 3,
        latitude: 0,
        longitude: 0,
        easting: 0,
        northing: 100,
        crs: 'EPSG:32725',
      ),
      _point(
        sequence: 4,
        latitude: 0,
        longitude: 1,
        easting: 100,
        northing: 0,
        crs: 'EPSG:32725',
      ),
    ];
    expect(
      service.measure(bowTie).issues.map((issue) => issue.code),
      contains('self_intersection'),
    );

    expect(
      service.measure(<SurveyPoint>[..._square().take(2)]).issues.map(
        (issue) => issue.code,
      ),
      contains('insufficient_vertices'),
    );
  });
}
