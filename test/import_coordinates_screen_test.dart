import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/sync_service.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/screens/import/import_coordinates_screen.dart';
import 'package:geofield/services/auth_service.dart';
import 'package:geofield/services/export_service.dart';
import 'package:geofield/services/import/import_file_service.dart';
import 'package:geofield/services/import/import_service.dart';

class _FakeAuthService extends AuthService {
  @override
  String? get currentUserId => 'user-1';
}

class _FakePicker extends ImportFilePicker {
  const _FakePicker(this.file);

  final SelectedImportFile file;

  @override
  Future<SelectedImportFile?> pickFile() async => file;
}

class _FakeStore extends ImportFileStore {
  const _FakeStore(this.bytes);

  final Uint8List bytes;

  @override
  Future<Uint8List> readBytes(SelectedImportFile file) async => bytes;

  @override
  Future<String> copyOriginal({
    required String batchId,
    required SelectedImportFile file,
  }) async =>
      'original.${file.extension}';
}

void main() {
  testWidgets('fluxo guiado confirma CRS, permite remover linha e grava lote',
      (tester) async {
    final AppDatabase db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);

    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(
        'seq;codigo;lat;lon\n'
        '1;A;-8,05;-34,90\n'
        '2;B;-8,06;-34,91\n',
      ),
    );
    final SelectedImportFile file = SelectedImportFile(
      name: 'pontos.csv',
      extension: 'csv',
      size: bytes.length,
    );
    final _FakeAuthService auth = _FakeAuthService();
    final ImportService service = ImportService(
      database: db,
      authService: auth,
      fileService: ImportFileService(store: _FakeStore(bytes)),
      syncService: SyncService(database: db, authService: auth),
    );
    final DateTime now = DateTime.utc(2026, 11, 30, 12);
    await db.into(db.surveys).insert(
          SurveysCompanion.insert(
            id: const Value('lev-1'),
            userId: const Value('user-1'),
            name: 'Levantamento existente',
            createdAt: now,
            updatedAt: now,
          ),
        );

    await tester.pumpWidget(
      MaterialApp(
        home: ImportCoordinatesScreen(
          surveyId: 'lev-1',
          surveyName: 'Levantamento existente',
          filePicker: _FakePicker(file),
          importService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1. Arquivo'), findsOneWidget);
    expect(find.text('Selecionar arquivo CSV/TXT'), findsOneWidget);

    await tester.tap(find.text('Selecionar arquivo CSV/TXT'));
    await tester.pumpAndSettle();

    expect(find.text('2. Interpretação'), findsOneWidget);
    expect(find.textContaining('Detecção: delimitador ;'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsWidgets);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('3. Colunas'), findsOneWidget);
    expect(find.text('Latitude'), findsOneWidget);
    expect(find.text('Longitude'), findsOneWidget);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('4. CRS'), findsOneWidget);
    expect(find.textContaining(kGpsAccuracyNotice), findsOneWidget);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('5. Revisão'), findsOneWidget);
    expect(find.text('2 pontos serão importados'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(2));

    // Desmarca a última linha: a exclusão é seletiva e não apaga o arquivo.
    await tester.tap(find.byType(CheckboxListTile).last);
    await tester.pumpAndSettle();
    expect(find.text('1 pontos serão importados'), findsOneWidget);

    await tester.tap(find.text('Confirmar importação'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Confirmar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('6. Resultado'), findsOneWidget);
    expect(find.text('Importação concluída'), findsOneWidget);
    expect(find.textContaining('1 pontos adicionados'), findsOneWidget);

    final List<SurveyPoint> points =
        await db.select(db.points).get();
    expect(points, hasLength(1));
    expect(points.single.source, PointSource.imported);
    expect(points.single.pointCode, 'A');
    expect(points.single.latitude, closeTo(-8.05, 1e-9));
    expect(points.single.longitude, closeTo(-34.9, 1e-9));
    expect(await db.select(db.importBatches).get(), hasLength(1));
  });
}
