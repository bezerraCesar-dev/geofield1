import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/home/home_screen.dart';
import 'package:geofield/screens/import/import_coordinates_screen.dart';
import 'package:geofield/screens/notes/notes_screen.dart';
import 'package:geofield/screens/photo/photo_screen.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({
    required this.inProgress,
    this.createdSurvey,
  }) : super(appDatabase);

  final List<Survey> inProgress;
  final Survey? createdSurvey;

  @override
  Stream<List<Survey>> watchInProgressSurveys() =>
      Stream<List<Survey>>.value(inProgress);

  @override
  Stream<Survey?> watchLatestFinishedSurvey() => Stream<Survey?>.value(null);

  @override
  Future<Survey> createSurvey({
    required String name,
    required String description,
  }) async {
    final Survey? prepared = createdSurvey;
    if (prepared != null) {
      return Survey(
        id: prepared.id,
        userId: prepared.userId,
        name: name,
        description: description.trim().isEmpty ? null : description.trim(),
        createdAt: prepared.createdAt,
        updatedAt: prepared.updatedAt,
        deleted: false,
        status: prepared.status,
      );
    }
    return Survey(
      id: 'criado-pela-home',
      userId: null,
      name: name,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      deleted: false,
    );
  }
}

Survey _activeSurvey() {
  return Survey(
    id: 'ativo-1',
    userId: null,
    name: 'Terreno ativo',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 2),
    deleted: false,
    status: SurveyStatus.inProgress,
  );
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required _FakeSurveyRepository repository,
}) async {
  await tester.pumpWidget(
    MaterialApp(home: HomeScreen(surveyRepository: repository)),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapQuickAccess(WidgetTester tester, String label) async {
  final Finder finder = find.text(label);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Acesso rápido começa por Importar coordenadas e não exporta CSV',
      (tester) async {
    await _pumpHome(
      tester,
      repository: _FakeSurveyRepository(inProgress: const <Survey>[]),
    );

    const Set<String> quickAccessTitles = <String>{
      'Importar coordenadas',
      'Registrar anotações',
      'Fotografar',
    };
    final List<Text> titles = tester.widgetList<Text>(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is Text && quickAccessTitles.contains(widget.data),
      ),
    ).toList();

    expect(
      titles.map((Text text) => text.data).toList(),
      <String>[
        'Importar coordenadas',
        'Registrar anotações',
        'Fotografar',
      ],
    );
    expect(find.text('Exportar CSV'), findsNothing);
  });

  testWidgets('Anotações e fotos recebem o surveyId do levantamento ativo',
      (tester) async {
    await _pumpHome(
      tester,
      repository: _FakeSurveyRepository(
        inProgress: <Survey>[_activeSurvey()],
      ),
    );

    await _tapQuickAccess(tester, 'Registrar anotações');
    expect(
      find.byWidgetPredicate(
        (Widget widget) => widget is NotesScreen && widget.surveyId == 'ativo-1',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    await _tapQuickAccess(tester, 'Fotografar');
    expect(
      find.byWidgetPredicate(
        (Widget widget) => widget is PhotoScreen && widget.surveyId == 'ativo-1',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Importar coordenadas usa o levantamento em andamento da Home',
      (tester) async {
    await _pumpHome(
      tester,
      repository: _FakeSurveyRepository(
        inProgress: <Survey>[_activeSurvey()],
      ),
    );

    await _tapQuickAccess(tester, 'Importar coordenadas');

    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is ImportCoordinatesScreen &&
            widget.surveyId == 'ativo-1' &&
            widget.surveyName == 'Terreno ativo',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Sem levantamento ativo, a Home cria um e abre a importação',
      (tester) async {
    await _pumpHome(
      tester,
      repository: _FakeSurveyRepository(
        inProgress: const <Survey>[],
        createdSurvey: Survey(
          id: 'criado-pela-home',
          userId: null,
          name: 'Terreno criado',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
          deleted: false,
        ),
      ),
    );

    await _tapQuickAccess(tester, 'Importar coordenadas');
    expect(find.text('Novo levantamento'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      'Terreno criado',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is ImportCoordinatesScreen &&
            widget.surveyId == 'criado-pela-home',
      ),
      findsOneWidget,
    );
  });
}
