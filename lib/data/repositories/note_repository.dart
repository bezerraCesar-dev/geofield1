import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../models/note.dart';
import '../../services/auth_service.dart';
import '../app_database.dart';

/// CRUD local das anotações sobre o Drift.
///
/// A sincronização remota das tabelas `notes`/`photos` ainda não foi ligada ao
/// `SyncService`: o schema remoto foi preparado, mas o pull/push automático
/// permanece restrito a surveys/points para não afetar a sincronização atual.
class NoteRepository {
  NoteRepository(
    this._db, {
    AuthService? authService,
    Uuid? uuid,
  })  : _authService = authService ?? AuthService(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final AuthService _authService;
  final Uuid _uuid;

  /// Anotações ativas de um levantamento, da mais recente para a mais antiga.
  Stream<List<Note>> watchNotesBySurvey(String surveyId) {
    final query = _db.select(_db.notes)
      ..where(
        (row) => row.surveyId.equals(surveyId) & row.deleted.equals(false),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.createdAt),
        (row) => OrderingTerm.desc(row.updatedAt),
      ]);
    return query.watch();
  }

  /// Total de anotações ativas de todos os levantamentos (usado no Perfil).
  Future<int> countAllNotes() async {
    final query = _db.select(_db.notes)
      ..where((row) => row.deleted.equals(false));
    final List<Note> rows = await query.get();
    return rows.length;
  }

  /// Insere uma anotação. `title` é neutro quando a UI não informa outro.
  Future<Note> addNote({
    required String surveyId,
    required String title,
    required String body,
  }) async {
    final DateTime now = DateTime.now().toUtc();
    final Note note = Note(
      id: _uuid.v4(),
      userId: _authService.currentUserId,
      surveyId: surveyId,
      title: title.trim().isEmpty ? 'Anotação' : title.trim(),
      body: body.trim(),
      createdAt: now,
      updatedAt: now,
      deleted: false,
    );
    await _db.into(_db.notes).insert(note.toCompanion());
    return note;
  }

  /// Exclusão lógica: nunca remove a linha do banco.
  Future<void> softDeleteNote(String id) async {
    await (_db.update(_db.notes)..where((row) => row.id.equals(id))).write(
      NotesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }
}
