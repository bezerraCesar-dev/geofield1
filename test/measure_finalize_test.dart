import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/measure/measure_screen.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({
    required this.survey,
    required this.finalizedIds,
  }) : super(appDatabase);

  final Survey? survey;
  final List<String> finalizedIds;

  @override
  Future<Survey?> getLatestSurvey() async => survey;

  @override
  Future<Survey?> getSurveyById(String id) async =>
      survey?.id == id ? survey : null;

  @override
  Future<void> finalizeSurvey(String id) async {
    finalizedIds.add(id);
  }
}

class _PopObserver extends NavigatorObserver {
  final List<String?> poppedRoutes = <String?>[];

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    poppedRoutes.add(route.settings.name);
    super.didPop(route, previousRoute);
  }
}

class _HostScreen extends StatelessWidget {
  const _HostScreen({required this.onPush});

  final VoidCallback onPush;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: onPush,
          child: const Text('Abrir Medir terreno'),
        ),
      ),
    );
  }
}

Survey _inProgressSurvey() {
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

Future<void> _tapActionFinalizar(WidgetTester tester) async {
  final Finder button = find.widgetWithText(FilledButton, 'Finalizar').first;
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _pumpHostAndOpenMeasure(
  WidgetTester tester, {
  required _FakeSurveyRepository repository,
  required _PopObserver observer,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      navigatorObservers: <NavigatorObserver>[observer],
      home: Builder(
        builder: (BuildContext context) {
          return _HostScreen(
            onPush: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'measure'),
                  builder: (_) => MeasureScreen(
                    initialSurveyId: 'lev-1',
                    surveyRepository: repository,
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('Abrir Medir terreno'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Finalizar em Medir terreno pede confirmação', (tester) async {
    final List<String> finalizedIds = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MeasureScreen(
          initialSurveyId: 'lev-1',
          surveyRepository: _FakeSurveyRepository(
            survey: _inProgressSurvey(),
            finalizedIds: finalizedIds,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapActionFinalizar(tester);

    expect(find.text('Finalizar levantamento?'), findsOneWidget);
    expect(
      find.textContaining('Deseja finalizar este levantamento?'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(finalizedIds, isEmpty);
  });

  testWidgets('Confirmar finalização grava o status e volta para a tela anterior',
      (tester) async {
    final List<String> finalizedIds = <String>[];
    final _PopObserver observer = _PopObserver();
    await _pumpHostAndOpenMeasure(
      tester,
      repository: _FakeSurveyRepository(
        survey: _inProgressSurvey(),
        finalizedIds: finalizedIds,
      ),
      observer: observer,
    );

    await _tapActionFinalizar(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Finalizar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(finalizedIds, <String>['lev-1']);
    expect(observer.poppedRoutes, contains('measure'));
    expect(find.text('Abrir Medir terreno'), findsOneWidget);
    expect(
      find.text('Levantamento finalizado com sucesso.'),
      findsOneWidget,
    );
  });

  testWidgets('Cancelar a confirmação não finaliza o levantamento',
      (tester) async {
    final List<String> finalizedIds = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MeasureScreen(
          initialSurveyId: 'lev-1',
          surveyRepository: _FakeSurveyRepository(
            survey: _inProgressSurvey(),
            finalizedIds: finalizedIds,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapActionFinalizar(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await tester.pumpAndSettle();

    expect(finalizedIds, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Finalizar sem levantamento ativo apenas avisa', (tester) async {
    final List<String> finalizedIds = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MeasureScreen(
          surveyRepository: _FakeSurveyRepository(
            survey: null,
            finalizedIds: finalizedIds,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A abertura sem surveyId já avisa; aguarda esse SnackBar terminar para
    // observar a mensagem específica do botão Finalizar.
    await tester.pump(const Duration(seconds: 5));

    await _tapActionFinalizar(tester);

    expect(
      find.text('Nenhum levantamento ativo para finalizar.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(finalizedIds, isEmpty);
  });
}
