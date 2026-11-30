import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:syncable/syncable.dart';
import 'package:uuid/uuid.dart';

import '../models/note.dart';
import '../models/photo.dart';
import '../models/point.dart';
import '../models/survey.dart';

part 'app_database.g.dart';

/// Banco local Drift. As tabelas seguem o contrato exigido por `syncable`:
/// `id`, `user_id`, `updated_at` e `deleted`.
@DriftDatabase(tables: [Surveys, Points, Notes, Photos])
class AppDatabase extends _$AppDatabase with SyncableDatabase {
  AppDatabase()
      : super(
          driftDatabase(
            name: 'geofield',
            web: DriftWebOptions(
              sqlite3Wasm: Uri.parse('sqlite3.wasm'),
              driftWorker: Uri.parse('drift_worker.js'),
            ),
          ),
        );

  @override
  int get schemaVersion => 3;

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

  /// Valores usados: `manual` ou `automatic`.
  TextColumn get source => text()();

  DateTimeColumn get capturedAt => dateTime().named('captured_at')();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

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

/// Instância única do banco local, injetada nos repositórios das telas.
///
/// Mantida fora do ciclo de vida de um widget para que a navegação entre telas
/// preserve os mesmos dados offline.
final AppDatabase appDatabase = AppDatabase();
