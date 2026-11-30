import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/surveys/survey_form_screen.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository() : super(appDatabase);

  final List<String> createdNames = <String>[];
  final List<String> updatedIds = <String>[];

  @override
  Future<Survey> createSurvey({
    required String name,
    required String description,
  }) async {
    createdNames.add(name);
    return Survey(
      id: 'criado-1',
      userId: null,
      name: name,
      description: description.trim().isEmpty ? null : description.trim(),
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      deleted: false,
    );
  }

  @override
  Future<Survey> updateSurvey(
    String id, {
    required String name,
    String? description,
  }) async {
    updatedIds.add(id);
    final String? trimmedDescription = description?.trim();
    return Survey(
      id: id,
      userId: null,
      name: name,
      description:
          trimmedDescription == null || trimmedDescription.isEmpty
              ? null
              : trimmedDescription,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
      deleted: false,
    );
  }
}

Future<void> _pumpFormHost(
  WidgetTester tester, {
  required _FakeSurveyRepository repository,
  Survey? surveyToEdit,
  required void Function(Survey? result) onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) {
          return TextButton(
            onPressed: () async {
              final Survey? result = await Navigator.of(context).push<Survey?>(
                MaterialPageRoute<Survey?>(
                  builder: (_) => SurveyFormScreen(
                    surveyToEdit: surveyToEdit,
                    surveyRepository: repository,
                  ),
                ),
              );
              onResult(result);
            },
            child: const Text('Abrir formulário'),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('Abrir formulário'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Salvar criação retorna o Survey criado', (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository();
    Survey? result;
    await _pumpFormHost(
      tester,
      repository: repository,
      onResult: (Survey? value) => result = value,
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      'Terreno novo',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(repository.createdNames, <String>['Terreno novo']);
    final Survey? saved = result;
    expect(saved, isNotNull);
    expect(saved!.id, 'criado-1');
    expect(saved.name, 'Terreno novo');
  });

  testWidgets('Salvar edição retorna o Survey atualizado', (tester) async {
    final _FakeSurveyRepository repository = _FakeSurveyRepository();
    final Survey existing = Survey(
      id: 'existente-1',
      userId: null,
      name: 'Terreno antigo',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      deleted: false,
    );
    Survey? result;
    await _pumpFormHost(
      tester,
      repository: repository,
      surveyToEdit: existing,
      onResult: (Survey? value) => result = value,
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      'Terreno editado',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(repository.updatedIds, <String>['existente-1']);
    final Survey? saved = result;
    expect(saved, isNotNull);
    expect(saved!.id, 'existente-1');
    expect(saved.name, 'Terreno editado');
  });
}
