import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/screens/survey_details/survey_details_screen.dart';
import 'package:geofield/services/csv_share_service.dart';
import 'package:geofield/services/export_service.dart';

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository({required this.status}) : super(appDatabase);

  final String status;

  @override
  Future<Survey?> getSurveyById(String id) async {
    return Survey(
      id: id,
      userId: null,
      name: 'Terreno finalizado',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
      deleted: false,
      status: status,
    );
  }
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository() : super(appDatabase);

  @override
  Stream<List<SurveyPoint>> watchPointsBySurvey(String surveyId) =>
      Stream<List<SurveyPoint>>.value(const <SurveyPoint>[]);
}

class _FakeExportService extends ExportService {
  _FakeExportService({this.shouldFail = false}) : super();

  final bool shouldFail;
  String? exportedSurveyId;

  @override
  Future<File> exportSurvey(String surveyId) async {
    exportedSurveyId = surveyId;
    if (shouldFail) throw StateError('falha de escrita');
    return File('levantamento-$surveyId.csv');
  }
}

class _FakeCsvShareService extends CsvShareService {
  _FakeCsvShareService({this.outcome = CsvShareOutcome.shared});

  final CsvShareOutcome outcome;
  File? sharedFile;
  String? sharedSubject;
  ui.Rect? sharedOrigin;

  @override
  Future<CsvShareOutcome> shareCsv(
    File file, {
    String? subject,
    ui.Rect? sharePositionOrigin,
  }) async {
    sharedFile = file;
    sharedSubject = subject;
    sharedOrigin = sharePositionOrigin;
    return outcome;
  }
}

Future<void> _pumpDetails(
  WidgetTester tester, {
  required String status,
  required _FakeExportService exportService,
  _FakeCsvShareService? shareService,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SurveyDetailsScreen(
        surveyId: 'lev-1',
        surveyName: 'Terreno finalizado',
        surveyRepository: _FakeSurveyRepository(status: status),
        pointRepository: _FakePointRepository(),
        exportService: exportService,
        csvShareService: shareService ?? _FakeCsvShareService(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapExport(WidgetTester tester) async {
  final Finder button = find.widgetWithText(OutlinedButton, 'Exportar CSV');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Levantamento finalizado exporta e compartilha seu CSV',
      (tester) async {
    final _FakeExportService exportService = _FakeExportService();
    final _FakeCsvShareService shareService = _FakeCsvShareService();
    await _pumpDetails(
      tester,
      status: SurveyStatus.finished,
      exportService: exportService,
      shareService: shareService,
    );

    expect(find.text('Exportar CSV'), findsOneWidget);

    await _tapExport(tester);

    expect(exportService.exportedSurveyId, 'lev-1');
    expect(shareService.sharedFile?.path, 'levantamento-lev-1.csv');
    expect(
      shareService.sharedSubject,
      'GeoField - Terreno finalizado',
    );
    expect(
      find.text('CSV pronto para compartilhar.'),
      findsOneWidget,
    );
  });

  testWidgets('Cancelamento da folha mantém o CSV salvo', (tester) async {
    final _FakeExportService exportService = _FakeExportService();
    final _FakeCsvShareService shareService = _FakeCsvShareService(
      outcome: CsvShareOutcome.dismissed,
    );
    await _pumpDetails(
      tester,
      status: SurveyStatus.finished,
      exportService: exportService,
      shareService: shareService,
    );

    await _tapExport(tester);

    expect(shareService.sharedFile?.path, 'levantamento-lev-1.csv');
    expect(
      find.text(
        'Compartilhamento cancelado. CSV salvo em levantamento-lev-1.csv.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Falha na escrita não abre o compartilhamento', (tester) async {
    final _FakeExportService exportService = _FakeExportService(
      shouldFail: true,
    );
    final _FakeCsvShareService shareService = _FakeCsvShareService();
    await _pumpDetails(
      tester,
      status: SurveyStatus.finished,
      exportService: exportService,
      shareService: shareService,
    );

    await _tapExport(tester);

    expect(exportService.exportedSurveyId, 'lev-1');
    expect(shareService.sharedFile, isNull);
    expect(
      find.text('Não foi possível compartilhar o CSV. Tente novamente.'),
      findsOneWidget,
    );
  });

  testWidgets('Levantamento em andamento não oferece Exportar CSV',
      (tester) async {
    final _FakeExportService exportService = _FakeExportService();
    final _FakeCsvShareService shareService = _FakeCsvShareService();
    await _pumpDetails(
      tester,
      status: SurveyStatus.inProgress,
      exportService: exportService,
      shareService: shareService,
    );

    expect(find.text('Exportar CSV'), findsNothing);
    expect(
      find.widgetWithText(FilledButton, 'Finalizar levantamento'),
      findsOneWidget,
    );
    expect(exportService.exportedSurveyId, isNull);
    expect(shareService.sharedFile, isNull);
  });
}
