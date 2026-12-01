import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:syncable/syncable.dart';
import 'package:uuid/uuid.dart';

import '../models/import_batch.dart';
import '../models/note.dart';
import '../models/photo.dart';
import '../models/point.dart';
import '../models/survey.dart';

part 'app_database.g.dart';

/// Banco local Drift. As tabelas seguem o contrato exigido por `syncable`:
/// `id`, `user_id`, `updated_at` e `deleted`.
@DriftDatabase(tables: [Surveys, Points, Notes, Photos, ImportBatches])
class AppDatabase extends _$AppDatabase with SyncableDatabase {
  /// [executor] permite usar um banco em memória nos testes sem alterar a
  /// instância real usada pelo aplicativo.
  AppDatabase({QueryExecutor? executor})
      : super(
          executor ??
              driftDatabase(
                name: 'geofield',
                web: DriftWebOptions(
                  sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                  driftWorker: Uri.parse('drift_worker.js'),
                ),
              ),
        );

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          // Status do levantamento: 'in_progress' ou 'finished'.
          // A coluna é adicionada sem quebrar bancos já existentes; o valor
          // padrão mantém todos os registros antigos como em andamento.
          if (from < 2) {
            await m.addColumn(surveys, surveys.status);
          }
          // Anotações e fotos são tabelas novas: criação não destrutiva.
          if (from < 3) {
            await m.createTable(notes);
            await m.createTable(photos);
          }
          // Importação de levantamentos profissionais: todas as colunas são
          // aditivas, com padrões seguros para pontos já existentes.
          if (from < 4) {
            await m.addColumn(points, points.sequence);
            await m.addColumn(points, points.pointCode);
            await m.addColumn(points, points.pointId);
            await m.addColumn(points, points.description);
            await m.addColumn(points, points.elevation);
            await m.addColumn(points, points.originalLatitude);
            await m.addColumn(points, points.originalLongitude);
            await m.addColumn(points, points.originalEasting);
            await m.addColumn(points, points.originalNorthing);
            await m.addColumn(points, points.sourceCrs);
            await m.addColumn(points, points.sourceUnit);
            await m.addColumn(points, points.equipmentAccuracy);
            await m.addColumn(points, points.equipmentQuality);
            await m.addColumn(points, points.importBatchId);
            await m.addColumn(points, points.sourceRow);
            await m.createTable(importBatches);
          }
        },
      );
}

@UseRowClass(Survey)
class Surveys extends Table implements SyncableTable {
  @override
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();

  @override
  TextColumn get userId => text().named('user_id').nullable()();

  @override
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  TextColumn get name => text()();

  TextColumn get description => text().nullable()();

  /// Estado do levantamento: 'in_progress' ou 'finished'.
  /// Valores definidos na decisão do usuário; não vieram do Figma.
  TextColumn get status =>
      text().withDefault(const Constant('in_progress'))();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  @override
  Set<Column> get primaryKey => {id};
}

@UseRowClass(SurveyPoint)
class Points extends Table implements SyncableTable {
  @override
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();

  @override
  TextColumn get userId => text().named('user_id').nullable()();

  @override
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  TextColumn get surveyId => text().named('survey_id')();

  RealColumn get latitude => real()();

  RealColumn get longitude => real()();

  RealColumn get accuracy => real().nullable()();

  /// Valores usados: `manual`, `automatic` ou `imported`.
  TextColumn get source => text()();

  DateTimeColumn get capturedAt => dateTime().named('captured_at')();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  /// Ordem do vértice. Pontos anteriores à importação recebem 0 e a ordem
  /// antiga por captura continua como critério secundário.
  IntColumn get sequence => integer().withDefault(const Constant(0))();

  TextColumn get pointCode => text().named('point_code').nullable()();

  TextColumn get pointId => text().named('point_id').nullable()();

  TextColumn get description => text().nullable()();

  RealColumn get elevation => real().nullable()();

  RealColumn get originalLatitude =>
      real().named('original_latitude').nullable()();

  RealColumn get originalLongitude =>
      real().named('original_longitude').nullable()();

  RealColumn get originalEasting =>
      real().named('original_easting').nullable()();

  RealColumn get originalNorthing =>
      real().named('original_northing').nullable()();

  TextColumn get sourceCrs => text().named('source_crs').nullable()();

  TextColumn get sourceUnit => text().named('source_unit').nullable()();

  RealColumn get equipmentAccuracy =>
      real().named('equipment_accuracy').nullable()();

  TextColumn get equipmentQuality =>
      text().named('equipment_quality').nullable()();

  TextColumn get importBatchId =>
      text().named('import_batch_id').nullable()();

  IntColumn get sourceRow => integer().named('source_row').nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@UseRowClass(Note)
class Notes extends Table implements SyncableTable {
  @override
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();

  @override
  TextColumn get userId => text().named('user_id').nullable()();

  @override
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  TextColumn get surveyId => text().named('survey_id')();

  TextColumn get title => text()();

  TextColumn get body => text()();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  @override
  Set<Column> get primaryKey => {id};
}

@UseRowClass(Photo)
class Photos extends Table implements SyncableTable {
  @override
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();

  @override
  TextColumn get userId => text().named('user_id').nullable()();

  @override
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  TextColumn get surveyId => text().named('survey_id')();

  /// Caminho absoluto do arquivo no dispositivo. O arquivo não é enviado ao
  /// Supabase Storage nesta etapa.
  TextColumn get imagePath => text().named('image_path')();

  DateTimeColumn get capturedAt => dateTime().named('captured_at')();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  @override
  Set<Column> get primaryKey => {id};
}

/// Metadados e parâmetros de cada importação de coordenadas profissionais.
///
/// O arquivo original permanece no armazenamento interno do dispositivo e
/// nunca é enviado ao Supabase nesta versão.
@UseRowClass(ImportBatch)
class ImportBatches extends Table implements SyncableTable {
  @override
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();

  @override
  TextColumn get userId => text().named('user_id').nullable()();

  @override
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  TextColumn get surveyId => text().named('survey_id')();

  TextColumn get fileName => text().named('file_name')();

  TextColumn get fileExtension => text().named('file_extension')();

  /// Caminho relativo ao diretório de importações do app.
  TextColumn get storedFilePath => text().named('stored_file_path')();

  /// JSON com delimitador, encoding, CRS, ordem e mapeamento confirmados.
  TextColumn get settingsJson => text().named('settings_json')();

  IntColumn get importedCount => integer().named('imported_count')();

  IntColumn get skippedCount => integer().named('skipped_count')();

  IntColumn get warningCount => integer().named('warning_count')();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  @override
  Set<Column> get primaryKey => {id};
}

/// Instância única do banco local, injetada nos repositórios das telas.
///
/// Mantida fora do ciclo de vida de um widget para que a navegação entre telas
/// preserve os mesmos dados offline.
final AppDatabase appDatabase = AppDatabase();
