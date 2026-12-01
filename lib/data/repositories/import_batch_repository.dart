import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../models/import_batch.dart';
import '../../services/auth_service.dart';
import '../app_database.dart';
import '../sync_service.dart';

/// CRUD local dos lotes de importação de coordenadas profissionais.
///
/// O lote é gravado na mesma transação dos pontos importados. A exclusão é
/// lógica, como no restante do app.
class ImportBatchRepository {
  ImportBatchRepository(
    this._db, {
    AuthService? authService,
    Uuid? uuid,
    SyncService? syncService,
  })  : _authService = authService ?? AuthService(),
        _uuid = uuid ?? const Uuid(),
        _syncService = syncService ?? SyncService.instance;

  final AppDatabase _db;
  final AuthService _authService;
  final Uuid _uuid;
  final SyncService? _syncService;

  Stream<List<ImportBatch>> watchBatchesBySurvey(String surveyId) {
    final query = _db.select(_db.importBatches)
      ..where(
        (row) => row.surveyId.equals(surveyId) & row.deleted.equals(false),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.createdAt),
      ]);
    return query.watch();
  }

  Future<List<ImportBatch>> batchesBySurvey(String surveyId) =>
      watchBatchesBySurvey(surveyId).first;

  Future<int> countAllBatches() async {
    final List<ImportBatch> rows =
        await (_db.select(_db.importBatches)
              ..where((row) => row.deleted.equals(false)))
            .get();
    return rows.length;
  }

  Future<ImportBatch> addBatch({
    required String surveyId,
    required String fileName,
    required String fileExtension,
    required String storedFilePath,
    required String settingsJson,
    required int importedCount,
    required int skippedCount,
    required int warningCount,
    DateTime? createdAt,
  }) async {
    final DateTime now = (createdAt ?? DateTime.now()).toUtc();
    final ImportBatch batch = ImportBatch(
      id: _uuid.v4(),
      userId: _authService.currentUserId,
      surveyId: surveyId,
      fileName: fileName,
      fileExtension: fileExtension,
      storedFilePath: storedFilePath,
      settingsJson: settingsJson,
      importedCount: importedCount,
      skippedCount: skippedCount,
      warningCount: warningCount,
      createdAt: now,
      updatedAt: now,
      deleted: false,
    );
    await _db.into(_db.importBatches).insert(batch.toCompanion());
    await _syncService?.pushBatch(batch);
    return batch;
  }

  /// Uso da sincronização: insere ou atualiza pelo id, sem duplicar.
  Future<void> upsertBatch(ImportBatch batch) async {
    await _db.into(_db.importBatches).insertOnConflictUpdate(batch.toCompanion());
  }

  Future<void> softDeleteBatch(String id) async {
    await (_db.update(_db.importBatches)..where((row) => row.id.equals(id)))
        .write(
      ImportBatchesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
    final ImportBatch? batch =
        await (_db.select(_db.importBatches)..where((r) => r.id.equals(id)))
            .getSingleOrNull();
    if (batch != null) await _syncService?.pushBatch(batch);
  }
}
