import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/measure/measure_screen.dart';
import 'package:geofield/services/current_position_service.dart';

class _FakePositionService implements CurrentPositionService {
  _FakePositionService(this.results);

  /// Resultados em ordem: [0] é a leitura ao abrir; [1] a do botão.
  final List<CurrentPositionResult> results;

  int readCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<CurrentPositionResult> readCurrentPosition() async {
    final int index = readCalls < results.length ? readCalls : results.length - 1;
    readCalls++;
    return results[index];
  }

  @override
  Future<bool> openSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Stream<Position> getPositionStream() => const Stream<Position>.empty();
}

/// Devolve a posição apenas quando o teste completar o [Completer], para
/// exercitar o caminho em que o `FlutterMap` já existe e o controller é movido
/// depois (`onMapReady` + `_moveMapToCurrentPosition`).
class _DelayedPositionService implements CurrentPositionService {
  _DelayedPositionService(this.initial);

  final Completer<CurrentPositionResult> initial;

  @override
  Future<CurrentPositionResult> readCurrentPosition() => initial.future;

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<Position> getPositionStream() => const Stream<Position>.empty();
}

/// Serviço de teste que controla a stream usada pelo modo de caminhamento.
class _WalkingPositionService implements CurrentPositionService {
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();

  @override
  Future<CurrentPositionResult> readCurrentPosition() async => _success();

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<Position> getPositionStream() => _positions.stream;

  void add(Position position) {
    if (!_positions.isClosed) _positions.add(position);
  }

  void close() {
    if (!_positions.isClosed) _positions.close();
  }
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository() : super(appDatabase);

  final List<SurveyPoint> points = <SurveyPoint>[];
  final StreamController<List<SurveyPoint>> _controller =
      StreamController<List<SurveyPoint>>.broadcast();

  @override
  Stream<List<SurveyPoint>> watchPointsBySurvey(String surveyId) {
    scheduleMicrotask(() {
      if (!_controller.isClosed) _controller.add(List.unmodifiable(points));
    });
    return _controller.stream;
  }

  @override
  Future<SurveyPoint> addPoint({
    required String surveyId,
    required double lat,
    required double lng,
    double? accuracy,
    required String source,
    DateTime? capturedAt,
  }) async {
    final DateTime now = DateTime.utc(2026, 1, 1, 12);
    final SurveyPoint point = SurveyPoint(
      id: 'p${points.length + 1}',
      userId: null,
      surveyId: surveyId,
      latitude: lat,
      longitude: lng,
      accuracy: accuracy,
      source: source,
      capturedAt: capturedAt ?? now,
      createdAt: now,
      updatedAt: now,
      deleted: false,
    );
    points.add(point);
    if (!_controller.isClosed) _controller.add(List.unmodifiable(points));
    return point;
  }
}

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({this.survey}) : super(appDatabase);

  final Survey? survey;

  @override
  Future<Survey?> getSurveyById(String id) async =>
      survey?.id == id ? survey : null;
}

Position _position({
  double latitude = -8.05,
  double longitude = -34.9,
  double? accuracy = 4.5,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.utc(2026, 2, 3, 14, 30),
    accuracy: accuracy ?? 0,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    hasAccuracy: accuracy != null,
  );
}

CurrentPositionResult _success({
  double latitude = -8.05,
  double longitude = -34.9,
  double? accuracy = 4.5,
}) {
  return CurrentPositionResult.success(
    _position(
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
    ),
  );
}

Survey _survey() {
  return Survey(
    id: 'lev-1',
    userId: null,
    name: 'Terreno atual',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 2),
    deleted: false,
    status: SurveyStatus.inProgress,
  );
}

Future<void> _pumpMeasure(
  WidgetTester tester, {
  required _FakePointRepository pointRepository,
  required CurrentPositionService positionService,
  Survey? survey,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MeasureScreen(
        initialSurveyId: survey == null ? null : 'lev-1',
        surveyRepository: _FakeSurveyRepository(survey: survey),
        pointRepository: pointRepository,
        currentPositionService: positionService,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapCollect(WidgetTester tester) async {
  final Finder button = find.text('+ Coletar ponto');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('abre no local atual, mostra marcador e atualiza ao coletar',
      (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _FakePositionService position = _FakePositionService(<
        CurrentPositionResult>[
      _success(),
      _success(latitude: -8.1874, longitude: -34.9221),
    ]);

    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
      survey: _survey(),
    );

    expect(position.readCalls, 1);
    final FlutterMap map = tester.widget(find.byType(FlutterMap));
    expect(map.options.initialCenter.latitude, -8.05);
    expect(map.options.initialCenter.longitude, -34.9);
    expect(map.options.initialZoom, 16);
    expect(map.mapController!.camera.center.latitude, closeTo(-8.05, 1e-6));
    expect(map.mapController!.camera.center.longitude, closeTo(-34.9, 1e-6));
    expect(find.byKey(const ValueKey<String>('current-location-marker')),
        findsOneWidget);

    await _tapCollect(tester);

    expect(position.readCalls, 2);
    expect(points.points, hasLength(1));
    expect(points.points.single.surveyId, 'lev-1');
    expect(points.points.single.source, 'automatic');
    expect(points.points.single.latitude, -8.1874);
    expect(points.points.single.longitude, -34.9221);
    expect(points.points.single.accuracy, 4.5);
    expect(
      points.points.single.capturedAt,
      DateTime.utc(2026, 2, 3, 14, 30),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Ponto capturado por GPS.'), findsOneWidget);
    expect(find.text('GPS • ± 4.5 m'), findsOneWidget);
    final FlutterMap mapAfter = tester.widget(find.byType(FlutterMap));
    expect(mapAfter.mapController!.camera.center.latitude, closeTo(-8.1874, 1e-6));
    expect(mapAfter.mapController!.camera.center.longitude, closeTo(-34.9221, 1e-6));
  });

  testWidgets('falha ao coletar avisa e não grava ponto', (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _FakePositionService position = _FakePositionService(<
        CurrentPositionResult>[
      _success(),
      CurrentPositionResult.failure(
        'Permissão de localização negada. O ponto não foi capturado.',
      ),
    ]);
    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
      survey: _survey(),
    );

    await _tapCollect(tester);

    expect(position.readCalls, 2);
    expect(points.points, isEmpty);
    expect(
      find.text('Permissão de localização negada. O ponto não foi capturado.'),
      findsOneWidget,
    );
  });

  testWidgets('negação permanente oferece abrir configurações', (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _FakePositionService position = _FakePositionService(<
        CurrentPositionResult>[
      _success(),
      CurrentPositionResult.failure(
        'Permissão de localização negada. Ative nas configurações do app.',
        canOpenSettings: true,
      ),
    ]);
    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
      survey: _survey(),
    );

    await _tapCollect(tester);

    expect(find.text('Abrir configurações'), findsOneWidget);
    await tester.tap(find.text('Abrir configurações'));
    await tester.pumpAndSettle();
    expect(position.openSettingsCalls, 1);
  });

  testWidgets('permissão negada ao abrir mantém a tela funcional',
      (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _FakePositionService position = _FakePositionService(<
        CurrentPositionResult>[
      CurrentPositionResult.failure(
        'Permissão de localização negada. Ative nas configurações do app.',
        canOpenSettings: true,
      ),
    ]);
    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
      survey: _survey(),
    );

    expect(position.readCalls, 1);
    expect(
      find.text('Permissão de localização negada. Ative nas configurações do app.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('current-location-marker')),
        findsNothing);
    expect(find.text('+ Coletar ponto'), findsOneWidget);
    expect(find.text('Inserir coordenadas manualmente'), findsOneWidget);
    final FlutterMap map = tester.widget(find.byType(FlutterMap));
    expect(map.options.initialCenter, const LatLng(0, 0));
    expect(map.options.initialZoom, 2);
  });

  testWidgets('posição que chega depois move o controller do mapa',
      (tester) async {
    final Completer<CurrentPositionResult> initial =
        Completer<CurrentPositionResult>();

    await _pumpMeasure(
      tester,
      pointRepository: _FakePointRepository(),
      positionService: _DelayedPositionService(initial),
      survey: _survey(),
    );

    final FlutterMap map = tester.widget(find.byType(FlutterMap));
    expect(map.options.initialCenter, const LatLng(0, 0));
    expect(map.mapController!.camera.center, const LatLng(0, 0));

    initial.complete(_success(latitude: -8.05, longitude: -34.9));
    await tester.pumpAndSettle();

    final FlutterMap moved = tester.widget(find.byType(FlutterMap));
    expect(moved.mapController!.camera.center.latitude, closeTo(-8.05, 1e-6));
    expect(moved.mapController!.camera.center.longitude, closeTo(-34.9, 1e-6));
    expect(find.byKey(const ValueKey<String>('current-location-marker')),
        findsOneWidget);
  });

  testWidgets('sem levantamento, coletar ponto não pede localização',
      (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _FakePositionService position =
        _FakePositionService(<CurrentPositionResult>[_success()]);
    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
    );

    await _tapCollect(tester);

    expect(position.readCalls, 0);
    expect(points.points, isEmpty);
  });

  testWidgets('tela não estoura em largura de 320 px', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpMeasure(
      tester,
      pointRepository: _FakePointRepository(),
      positionService: _FakePositionService(
        <CurrentPositionResult>[_success()],
      ),
      survey: _survey(),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('+ Coletar ponto'), findsOneWidget);
  });

  testWidgets('caminhamento descarta precisão baixa e resume 3 pontos',
      (tester) async {
    final _FakePointRepository points = _FakePointRepository();
    final _WalkingPositionService position = _WalkingPositionService();
    addTearDown(position.close);

    await _pumpMeasure(
      tester,
      pointRepository: points,
      positionService: position,
      survey: _survey(),
    );

    final Finder start = find.text('Iniciar caminhamento');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(find.text('Parar caminhamento'), findsOneWidget);
    expect(find.textContaining('Caminhamento em andamento'), findsOneWidget);

    // Posição com erro estimado acima de 20 m não vira ponto.
    position.add(_position(latitude: -8.2, longitude: -35, accuracy: 35));
    await tester.pumpAndSettle();
    expect(points.points, isEmpty);

    for (int i = 1; i <= 3; i++) {
      position.add(
        _position(
          latitude: -8.05 + (i * 0.0001),
          longitude: -34.9 + (i * 0.0001),
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(points.points, hasLength(3));
    expect(
      points.points.every(
        (SurveyPoint point) =>
            point.source == 'automatic' && point.accuracy == 4.5,
      ),
      isTrue,
    );
    expect(
      find.text('Caminhamento em andamento • 3 pontos'),
      findsOneWidget,
    );

    expect(find.text('Parar caminhamento'), findsOneWidget);

    // Fechar a stream dispara `onDone`, que usa o mesmo `_stopWalking()` do
    // botão e evita depender de hit-test do widget em tests com mapa.
    position.close();
    // `StreamSubscription.cancel()` completa em um microtask fora do ciclo do
    // tester; um pump com duração avança o relógio falso e permite o rebuild.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Iniciar caminhamento'), findsOneWidget);
    expect(find.text('Caminhamento concluído'), findsOneWidget);
    expect(find.textContaining('Área:'), findsOneWidget);
    expect(find.textContaining('Perímetro:'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Caminhamento concluído'), findsNothing);
  });
}
