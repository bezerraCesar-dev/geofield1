import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/survey_details/survey_details_screen.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({required this.survey, required this.finalizedIds})
    : super(appDatabase);

  Survey survey;
  final List<String> finalizedIds;

  @override
  Future<Survey?> getSurveyById(String id) async =>
      survey.id == id ? survey : null;

  @override
  Future<void> finalizeSurvey(String id) async {
    finalizedIds.add(id);
    survey = Survey(
      id: survey.id,
      userId: survey.userId,
      name: survey.name,
      description: survey.description,
      createdAt: survey.createdAt,
      updatedAt: DateTime.utc(2026, 1, 3),
      deleted: survey.deleted,
      status: SurveyStatus.finished,
    );
  }
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository() : super(appDatabase);

  @override
  Stream<List<SurveyPoint>> watchPointsBySurvey(String surveyId) =>
      Stream<List<SurveyPoint>>.value(const <SurveyPoint>[]);
}

Survey _survey({required String status}) {
  return Survey(
    id: 'lev-1',
    userId: null,
    name: 'Terreno atual',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 2),
    deleted: false,
    status: status,
  );
}

Future<void> _pumpDetails(
  WidgetTester tester, {
  required _FakeSurveyRepository repository,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SurveyDetailsScreen(
        surveyId: 'lev-1',
        surveyName: 'Terreno atual',
        surveyRepository: repository,
        pointRepository: _FakePointRepository(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapFinalize(WidgetTester tester) async {
  final Finder button = find.widgetWithText(
    FilledButton,
    'Finalizar levantamento',
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Finalizar em Detalhes pede confirmação', (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository(
      survey: _survey(status: SurveyStatus.inProgress),
      finalizedIds: <String>[],
    );
    await _pumpDetails(tester, repository: repository);

    await _tapFinalize(tester);

    expect(find.text('Finalizar levantamento?'), findsOneWidget);
    expect(
      find.textContaining('Deseja finalizar este levantamento?'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(repository.finalizedIds, isEmpty);
  });

  testWidgets('Confirmar finalização grava o status e oculta o botão',
      (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository(
      survey: _survey(status: SurveyStatus.inProgress),
      finalizedIds: <String>[],
    );
    await _pumpDetails(tester, repository: repository);

    await _tapFinalize(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Finalizar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.finalizedIds, <String>['lev-1']);
    expect(find.text('Levantamento finalizado com sucesso.'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Finalizar levantamento'),
      findsNothing,
    );
    expect(find.text('Finalizado'), findsWidgets);
  });

  testWidgets('Cancelar a confirmação não finaliza o levantamento',
      (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository(
      survey: _survey(status: SurveyStatus.inProgress),
      finalizedIds: <String>[],
    );
    await _pumpDetails(tester, repository: repository);

    await _tapFinalize(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await tester.pumpAndSettle();

    expect(repository.finalizedIds, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Levantamento já finalizado não oferece finalizar', (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository(
      survey: _survey(status: SurveyStatus.finished),
      finalizedIds: <String>[],
    );
    await _pumpDetails(tester, repository: repository);

    expect(
      find.widgetWithText(FilledButton, 'Finalizar levantamento'),
      findsNothing,
    );
    expect(repository.finalizedIds, isEmpty);
  });
}
