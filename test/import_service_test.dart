import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/sync_service.dart';
import 'package:geofield/models/import/import_field.dart';
import 'package:geofield/models/import/import_preview.dart';
import 'package:geofield/models/import/import_settings.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/services/auth_service.dart';
import 'package:geofield/services/import/import_file_service.dart';
import 'package:geofield/services/import/import_service.dart';

class _FakeAuthService extends AuthService {
  @override
  String? get currentUserId => 'user-1';
}

class _FakeStore extends ImportFileStore {
  _FakeStore(this.bytes);

  final Uint8List bytes;
  final List<String> copiedBatches = <String>[];

  @override
  Future<Uint8List> readBytes(SelectedImportFile file) async => bytes;

  @override
  Future<String> copyOriginal({
    required String batchId,
    required SelectedImportFile file,
  }) async {
    copiedBatches.add(batchId);
    return 'original.${file.extension}';
  }
}

void main() {
  late AppDatabase db;
  late _FakeStore store;
  late ImportService service;
  late SelectedImportFile file;
  late ImportSettings settings;

  final DateTime now = DateTime.utc(2026, 11, 30, 12);

  setUp(() async {
    db = AppDatabase(executor: NativeDatabase.memory());
    store = _FakeStore(
      Uint8List.fromList(
        utf8.encode(
          'seq,codigo,lat,lon,z,precisao\n'
          '2,B,-8.05,-34.90,12.5,0.08\n'
          '1,A,-8.06,-34.91,10.0,0.05\n',
        ),
      ),
    );
    final _FakeAuthService auth = _FakeAuthService();
    service = ImportService(
      database: db,
      authService: auth,
      fileService: ImportFileService(store: store),
      syncService: SyncService(database: db, authService: auth),
    );
    file = SelectedImportFile(
      name: 'pontos.csv',
      extension: 'csv',
      size: store.bytes.length,
    );
    settings = ImportSettings(
      delimiter: ',',
      hasHeader: true,
      encoding: 'utf8',
      decimalSeparator: '.',
      coordinateOrder: CoordinateOrder.latLon,
      crsCode: 'EPSG:4326',
      unit: 'degree',
      useSequenceColumn: true,
      columnMapping: <ImportField, int>{
        ImportField.sequence: 0,
        ImportField.pointCode: 1,
        ImportField.latitude: 2,
        ImportField.longitude: 3,
        ImportField.elevation: 4,
        ImportField.accuracy: 5,
      },
    );

    await db
        .into(db.surveys)
        .insert(
          SurveysCompanion.insert(
            id: const Value('survey-1'),
            userId: const Value('user-1'),
            name: 'Levantamento existente',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.points)
        .insert(
          PointsCompanion.insert(
            id: const Value('ponto-antigo'),
            userId: const Value('user-1'),
            surveyId: 'survey-1',
            latitude: -8.04,
            longitude: -34.89,
            source: PointSource.manual,
            capturedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'análise não grava nada e mantém o preview antes da confirmação',
    () async {
      final ImportAnalysis analysis = await service.analyze(
        file: file,
        settings: settings,
      );

      expect(analysis.preview.importedCount, 2);
      expect(analysis.preview.importableRows.first.pointCode, 'A');
      expect(
        (await db.select(db.points).get()).map((point) => point.id),
        <String>['ponto-antigo'],
      );
      expect((await db.select(db.importBatches).get()), isEmpty);
      expect(store.copiedBatches, isEmpty);
    },
  );

  test('preview devolve a mesma lista importável ordenada', () async {
    final ImportAnalysis analysis = await service.analyze(
      file: file,
      settings: settings,
    );

    final List<InterpretedImportPoint> first = analysis.preview.importableRows;
    final List<InterpretedImportPoint> second = analysis.preview.importableRows;

    expect(identical(first, second), isTrue);
    expect(first.map((row) => row.pointCode).toList(), <String>['A', 'B']);
  });

  test(
    'confirmação grava lote e pontos aditivamente, preservando os antigos',
    () async {
      final ImportAnalysis analysis = await service.analyze(
        file: file,
        settings: settings,
      );
      final ImportResult result = await service.commit(
        surveyId: 'survey-1',
        file: file,
        preview: analysis.preview,
      );

      expect(result.importedCount, 2);
      expect(store.copiedBatches, <String>[result.batchId]);

      final List<SurveyPoint> points = await PointRepository(db)
          .pointsBySurvey('survey-1');
      expect(points, hasLength(3));
      expect(points.first.id, 'ponto-antigo');

      final SurveyPoint importedA = points.firstWhere(
        (point) => point.pointCode == 'A',
      );
      expect(importedA.source, PointSource.imported);
      expect(importedA.sequence, 1);
      expect(importedA.latitude, closeTo(-8.06, 1e-9));
      expect(importedA.longitude, closeTo(-34.91, 1e-9));
      expect(importedA.elevation, 10);
      expect(importedA.equipmentAccuracy, 0.05);
      expect(importedA.sourceCrs, 'EPSG:4326');
      expect(importedA.originalLatitude, closeTo(-8.06, 1e-9));
      expect(importedA.originalLongitude, closeTo(-34.91, 1e-9));
      expect(importedA.importBatchId, result.batchId);
      expect(importedA.sourceRow, 3);

      final List<dynamic> batches = await db.select(db.importBatches).get();
      expect(batches, hasLength(1));
      expect((batches.first as dynamic).storedFilePath, 'original.csv');
      expect((batches.first as dynamic).importedCount, 2);
    },
  );

  test(
    'reimportação adiciona um novo lote sem alterar pontos anteriores',
    () async {
      for (int index = 0; index < 2; index++) {
        final ImportAnalysis analysis = await service.analyze(
          file: file,
          settings: settings,
        );
        await service.commit(
          surveyId: 'survey-1',
          file: file,
          preview: analysis.preview,
        );
      }

      expect(await db.select(db.points).get(), hasLength(5));
      expect(await db.select(db.importBatches).get(), hasLength(2));
      expect(store.copiedBatches, hasLength(2));
      expect(store.copiedBatches.first != store.copiedBatches.last, isTrue);
    },
  );

  test('linha desmarcada no preview não é gravada', () async {
    final ImportAnalysis analysis = await service.analyze(
      file: file,
      settings: settings,
    );
    final int excludedRow = analysis.preview.importableRows.last.sourceRow;
    final ImportPreview filtered = analysis.preview.withRowExcluded(
      excludedRow,
      true,
    );
    final ImportResult result = await service.commit(
      surveyId: 'survey-1',
      file: file,
      preview: filtered,
    );

    expect(result.importedCount, 1);
    expect(await db.select(db.points).get(), hasLength(2));
  });
}
