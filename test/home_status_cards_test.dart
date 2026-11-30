import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/home/home_screen.dart';

Survey _survey({
  required String id,
  required String name,
  required String status,
}) {
  return Survey(
    id: id,
    userId: null,
    name: name,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 2),
    deleted: false,
    status: status,
  );
}

/// Repositório fake: evita tocar no Drift durante os testes da Home.
class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({
    required this.inProgress,
    required this.finished,
  }) : super(appDatabase);

  final List<Survey> inProgress;
  final Survey? finished;

  @override
  Stream<List<Survey>> watchInProgressSurveys() =>
      Stream<List<Survey>>.value(inProgress);

  @override
  Stream<Survey?> watchLatestFinishedSurvey() => Stream<Survey?>.value(finished);
}

void main() {
  testWidgets(
    'Home mantém o card de andamento e oculta o último quando não há finalizado',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            surveyRepository: _FakeSurveyRepository(
              inProgress: const <Survey>[],
              finished: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Levantamento em andamento'), findsOneWidget);
      expect(find.text('Nenhum levantamento em andamento'), findsOneWidget);
      expect(find.text('Último levantamento'), findsNothing);
      expect(find.text('Nenhum levantamento finalizado ainda'), findsNothing);
    },
  );

  testWidgets(
    'Home mostra o último levantamento quando há um finalizado',
    (tester) async {
      final Survey current = _survey(
        id: 'atual',
        name: 'Terreno atual',
        status: SurveyStatus.inProgress,
      );
      final Survey finished = _survey(
        id: 'finalizado',
        name: 'Terreno finalizado',
        status: SurveyStatus.finished,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            surveyRepository: _FakeSurveyRepository(
              inProgress: <Survey>[current],
              finished: finished,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Terreno atual'), findsOneWidget);
      expect(find.text('Último levantamento'), findsOneWidget);
      expect(find.text('Terreno finalizado'), findsOneWidget);
    },
  );
}
