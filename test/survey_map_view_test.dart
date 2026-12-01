import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/survey_map_view/survey_map_view_screen.dart';
import 'package:geofield/services/geo_calculation_service.dart';
import 'package:geofield/services/survey_measurement_service.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository() : super(appDatabase);

  @override
  Future<Survey?> getSurveyById(String id) async => Survey(
    id: id,
    userId: null,
    name: 'Levantamento importado',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 2),
    deleted: false,
    status: SurveyStatus.finished,
  );
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository(this.points) : super(appDatabase);

  final List<SurveyPoint> points;

  @override
  Stream<List<SurveyPoint>> watchPointsBySurvey(String surveyId) =>
      Stream<List<SurveyPoint>>.value(points);
}

SurveyPoint _point({
  required int sequence,
  required double latitude,
  required double longitude,
  String? pointCode,
  String? crs,
  double? easting,
  double? northing,
  String? description,
}) {
  return SurveyPoint(
    id: 'ponto-$sequence',
    userId: null,
    surveyId: 'lev-1',
    latitude: latitude,
    longitude: longitude,
    accuracy: null,
    source: PointSource.imported,
    capturedAt: DateTime.utc(2026, 1, 1, 12, sequence),
    createdAt: DateTime.utc(2026, 1, 1, 12, sequence),
    updatedAt: DateTime.utc(2026, 1, 1, 12, sequence),
    deleted: false,
    sequence: sequence,
    pointCode: pointCode,
    sourceCrs: crs,
    originalEasting: easting,
    originalNorthing: northing,
    description: description,
  );
}

class _CountingMeasurementService extends SurveyMeasurementService {
  int calls = 0;

  @override
  MeasurementResult measure(List<SurveyPoint> points) {
    calls++;
    return super.measure(points);
  }
}

Future<void> _pumpMap(
  WidgetTester tester, {
  required List<SurveyPoint> points,
  SurveyMeasurementService? measurementService,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SurveyMapViewScreen(
        surveyId: 'lev-1',
        surveyName: 'Levantamento importado',
        surveyRepository: _FakeSurveyRepository(),
        pointRepository: _FakePointRepository(points),
        measurementService:
            measurementService ?? const SurveyMeasurementService(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Marcadores usam as coordenadas WGS84 exatas dos pontos', (
    tester,
  ) async {
    const double latitude = -23.550523456;
    const double longitude = -46.633308123;
    await _pumpMap(
      tester,
      points: <SurveyPoint>[
        _point(sequence: 1, latitude: latitude, longitude: longitude),
        _point(
          sequence: 2,
          latitude: latitude + 0.0004,
          longitude: longitude + 0.0004,
        ),
      ],
    );

    final MarkerLayer layer = tester.widget<MarkerLayer>(
      find.byType(MarkerLayer),
    );
    expect(layer.markers.first.point, const LatLng(latitude, longitude));

    final FlutterMap map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(
      map.options.initialCenter,
      const LatLng(latitude + 0.0002, longitude + 0.0002),
    );
    expect(map.options.initialZoom, greaterThan(2));

    expect(find.text('2 pontos no mapa'), findsOneWidget);
  });

  testWidgets('Toque no marcador referencia código, coordenadas e origem', (
    tester,
  ) async {
    const double latitude = -22.9068441234567;
    const double longitude = -43.1728971234567;
    await _pumpMap(
      tester,
      points: <SurveyPoint>[
        _point(
          sequence: 7,
          latitude: latitude,
          longitude: longitude,
          pointCode: 'P-77',
          crs: 'EPSG:31983',
          easting: 500123.456789,
          northing: 7465123.456789,
          description: 'Vértice de conferência',
        ),
      ],
    );

    await tester.tap(find.byKey(const Key('survey-point-tap-0')));
    await tester.pumpAndSettle();

    expect(find.textContaining('P-77 · importado'), findsOneWidget);
    expect(
      find.text('Latitude: ${formatCoordinate(latitude)}'),
      findsOneWidget,
    );
    expect(
      find.text('Longitude: ${formatCoordinate(longitude)}'),
      findsOneWidget,
    );
    expect(find.text('WGS84 (coordenada exibida no mapa)'), findsOneWidget);
    expect(find.text('CRS de origem: EPSG:31983'), findsOneWidget);
    expect(
      find.text(
        'Original: E ${formatCoordinate(500123.456789)} / '
        'N ${formatCoordinate(7465123.456789)}',
      ),
      findsOneWidget,
    );
    expect(find.text('Vértice de conferência'), findsOneWidget);
    expect(
      find.textContaining('Pontos importados exibidos em WGS84'),
      findsOneWidget,
    );
  });

  testWidgets('Tocar no marcador não recalcula área e perímetro', (
    tester,
  ) async {
    final _CountingMeasurementService measurement =
        _CountingMeasurementService();
    await _pumpMap(
      tester,
      points: <SurveyPoint>[
        _point(
          sequence: 7,
          latitude: -22.9068441234567,
          longitude: -43.1728971234567,
          pointCode: 'P-77',
        ),
      ],
      measurementService: measurement,
    );

    expect(measurement.calls, 1);

    await tester.tap(find.byKey(const Key('survey-point-tap-0')));
    await tester.pumpAndSettle();

    expect(measurement.calls, 1);
    expect(find.textContaining('P-77 · importado'), findsOneWidget);
  });

  testWidgets('Sem pontos, exibe aviso e nenhum marcador', (tester) async {
    await _pumpMap(tester, points: const <SurveyPoint>[]);

    final MarkerLayer layer = tester.widget<MarkerLayer>(
      find.byType(MarkerLayer),
    );
    expect(layer.markers, isEmpty);
    expect(
      find.text('Nenhum ponto registrado neste levantamento'),
      findsOneWidget,
    );
  });

  test('Zoom inicial acompanha a extensão das coordenadas', () {
    expect(initialZoomForPoints(const <LatLng>[]), 2);
    expect(initialZoomForPoints(const <LatLng>[LatLng(-23, -46)]), 18);
    expect(
      initialZoomForPoints(const <LatLng>[LatLng(-23, -46), LatLng(-22, -45)]),
      4,
    );
    expect(
      initialZoomForPoints(const <LatLng>[
        LatLng(-23, -46),
        LatLng(-23.005, -46.005),
      ]),
      15,
    );
  });
}
