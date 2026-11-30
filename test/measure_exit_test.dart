import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/measure/measure_screen.dart';
import 'package:geofield/services/current_position_service.dart';

Position _fakePosition() {
  return Position(
    latitude: -8.05,
    longitude: -34.9,
    timestamp: DateTime.utc(2026, 1, 1),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

class _ImmediatePositionService implements CurrentPositionService {
  const _ImmediatePositionService();

  @override
  Future<CurrentPositionResult> readCurrentPosition() async =>
      CurrentPositionResult.success(_fakePosition());

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<Position> getPositionStream() => const Stream<Position>.empty();
}

class _PendingPositionService implements CurrentPositionService {
  _PendingPositionService(this.completer);

  final Completer<CurrentPositionResult> completer;

  @override
  Future<CurrentPositionResult> readCurrentPosition() => completer.future;

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<Position> getPositionStream() => const Stream<Position>.empty();
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository() : super(appDatabase);

  @override
  Future<SurveyPoint> addPoint({
    required String surveyId,
    required double lat,
    required double lng,
    double? accuracy,
    required String source,
    DateTime? capturedAt,
  }) async {
    final DateTime now = DateTime.utc(2026, 1, 1);
    return SurveyPoint(
      id: 'p1',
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
  }
}

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository() : super(appDatabase);

  @override
  Future<Survey?> getSurveyById(String id) async => Survey(
        id: 'lev-1',
        userId: null,
        name: 'Terreno',
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
        deleted: false,
        status: SurveyStatus.inProgress,
      );
}

Future<void> _openMeasure(
  WidgetTester tester, {
  required CurrentPositionService positionService,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MeasureScreen(
                  initialSurveyId: 'lev-1',
                  surveyRepository: _FakeSurveyRepository(),
                  pointRepository: _FakePointRepository(),
                  currentPositionService: positionService,
                ),
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

Future<void> _popMeasure(WidgetTester tester) async {
  final Finder back = find.byIcon(Icons.chevron_left);
  await tester.ensureVisible(back);
  await tester.pumpAndSettle();
  await tester.tap(back);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sair da tela depois de coletar não gera assertion',
      (tester) async {
    await _openMeasure(
      tester,
      positionService: const _ImmediatePositionService(),
    );

    final Finder collect = find.text('+ Coletar ponto');
    await tester.ensureVisible(collect);
    await tester.pumpAndSettle();
    await tester.tap(collect);
    await tester.pumpAndSettle();

    await _popMeasure(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('sair enquanto a posição está sendo lida não gera assertion',
      (tester) async {
    final Completer<CurrentPositionResult> completer =
        Completer<CurrentPositionResult>();
    await _openMeasure(
      tester,
      positionService: _PendingPositionService(completer),
    );

    // Sai com a leitura ainda em voo e só então conclui a Future: é o cenário
    // onde um setState sem `mounted` causaria o erro de ciclo de vida.
    await _popMeasure(tester);
    completer.complete(
      CurrentPositionResult.success(_fakePosition()),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('abrir'), findsOneWidget);
  });
}
