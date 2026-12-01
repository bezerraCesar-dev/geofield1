import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/sync_service.dart';
import 'package:geofield/models/import_batch.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/services/auth_service.dart';

class _FakeAuthService extends AuthService {
  @override
  String? get currentUserId => 'user-1';
}

Survey _survey({
  required String id,
  required String name,
  required DateTime updatedAt,
}) {
  return Survey(
    id: id,
    userId: 'user-1',
    name: name,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: updatedAt,
    deleted: false,
  );
}

SurveyPoint _point({
  required String id,
  required DateTime updatedAt,
  required double latitude,
}) {
  return SurveyPoint(
    id: id,
    userId: 'user-1',
    surveyId: 'survey-1',
    latitude: latitude,
    longitude: -34.9,
    source: PointSource.imported,
    capturedAt: DateTime.utc(2026, 1, 1),
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: updatedAt,
    deleted: false,
    sequence: 1,
  );
}

ImportBatch _batch({
  required String id,
  required DateTime updatedAt,
  required String fileName,
}) {
  return ImportBatch(
    id: id,
    userId: 'user-1',
    surveyId: 'survey-1',
    fileName: fileName,
    fileExtension: 'csv',
    storedFilePath: 'original.csv',
    settingsJson: '{}',
    importedCount: 10,
    skippedCount: 0,
    warningCount: 0,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: updatedAt,
    deleted: false,
  );
}

void main() {
  late AppDatabase db;
  late SyncService sync;

  setUp(() {
    db = AppDatabase(executor: NativeDatabase.memory());
    sync = SyncService(database: db, authService: _FakeAuthService());
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'upsertSurveys aplica remoto mais novo e preserva local mais novo',
    () async {
      final Survey local = _survey(
        id: 's1',
        name: 'Local',
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final Survey remote = _survey(
        id: 's1',
        name: 'Remoto novo',
        updatedAt: DateTime.utc(2026, 1, 2),
      );
      await db.into(db.surveys).insert(local.toCompanion());

      await sync.upsertSurveys(<Map<String, dynamic>>[remote.toJson()]);

      final Survey applied = await (db.select(
        db.surveys,
      )..where((Surveys table) => table.id.equals('s1'))).getSingle();
      expect(applied.name, 'Remoto novo');

      await sync.upsertSurveys(<Map<String, dynamic>>[local.toJson()]);

      final Survey unchanged = await (db.select(
        db.surveys,
      )..where((Surveys table) => table.id.equals('s1'))).getSingle();
      expect(unchanged.name, 'Remoto novo');
    },
  );

  test(
    'upsertSurveys respeita a versão mais recente dentro do próprio lote',
    () async {
      final Survey older = _survey(
        id: 's1',
        name: 'Mais antigo',
        updatedAt: DateTime.utc(2026, 1, 2),
      );
      final Survey newer = _survey(
        id: 's1',
        name: 'Mais novo',
        updatedAt: DateTime.utc(2026, 1, 3),
      );

      await sync.upsertSurveys(<Map<String, dynamic>>[
        older.toJson(),
        newer.toJson(),
        older.toJson(),
      ]);

      final Survey applied = await (db.select(
        db.surveys,
      )..where((Surveys table) => table.id.equals('s1'))).getSingle();
      expect(applied.name, 'Mais novo');
    },
  );

  test('upsertPoints aplica remoto mais novo e ignora versão antiga', () async {
    final SurveyPoint local = _point(
      id: 'p1',
      updatedAt: DateTime.utc(2026, 1, 1),
      latitude: -8.0,
    );
    final SurveyPoint remote = _point(
      id: 'p1',
      updatedAt: DateTime.utc(2026, 1, 2),
      latitude: -8.1,
    );
    await db.into(db.points).insert(local.toCompanion());

    await sync.upsertPoints(<Map<String, dynamic>>[
      remote.toJson(),
      local.toJson(),
    ]);

    final SurveyPoint applied = await (db.select(
      db.points,
    )..where((Points table) => table.id.equals('p1'))).getSingle();
    expect(applied.latitude, closeTo(-8.1, 1e-9));
  });

  test('upsertBatches aplica remoto mais novo', () async {
    final ImportBatch local = _batch(
      id: 'b1',
      updatedAt: DateTime.utc(2026, 1, 1),
      fileName: 'antigo.csv',
    );
    final ImportBatch remote = _batch(
      id: 'b1',
      updatedAt: DateTime.utc(2026, 1, 2),
      fileName: 'novo.csv',
    );
    await db.into(db.importBatches).insert(local.toCompanion());

    await sync.upsertBatches(<Map<String, dynamic>>[remote.toJson()]);

    final ImportBatch applied = await (db.select(
      db.importBatches,
    )..where((ImportBatches table) => table.id.equals('b1'))).getSingle();
    expect(applied.fileName, 'novo.csv');
  });
}
