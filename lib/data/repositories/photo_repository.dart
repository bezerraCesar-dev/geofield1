import 'dart:io';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../models/photo.dart';
import '../../services/auth_service.dart';
import '../app_database.dart';

/// CRUD local das fotos sobre o Drift.
///
/// O arquivo fica apenas no dispositivo; o banco guarda somente o caminho.
/// A sincronização remota das tabelas `notes`/`photos` ainda não foi ligada ao
/// `SyncService`: o schema remoto foi preparado, mas pull/push permanece
/// restrito a surveys/points para não afetar a sincronização atual.
class PhotoRepository {
  PhotoRepository(
    this._db, {
    AuthService? authService,
    Uuid? uuid,
  })  : _authService = authService ?? AuthService(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final AuthService _authService;
  final Uuid _uuid;

  /// Fotos ativas de um levantamento, da mais recente para a mais antiga.
  Stream<List<Photo>> watchPhotosBySurvey(String surveyId) {
    final query = _db.select(_db.photos)
      ..where(
        (row) => row.surveyId.equals(surveyId) & row.deleted.equals(false),
      )
      ..orderBy([(row) => OrderingTerm.desc(row.capturedAt)]);
    return query.watch();
  }

  /// Total de fotos ativas de todos os levantamentos (usado no Perfil).
  Future<int> countAllPhotos() async {
    final query = _db.select(_db.photos)
      ..where((row) => row.deleted.equals(false));
    final List<Photo> rows = await query.get();
    return rows.length;
  }

  /// Registra o caminho de uma foto já salva no dispositivo.
  Future<Photo> addPhoto({
    required String surveyId,
    required String imagePath,
    DateTime? capturedAt,
  }) async {
    final DateTime now = DateTime.now().toUtc();
    final DateTime captured = (capturedAt ?? now).toUtc();
    final Photo photo = Photo(
      id: _uuid.v4(),
      userId: _authService.currentUserId,
      surveyId: surveyId,
      imagePath: imagePath,
      capturedAt: captured,
      createdAt: now,
      updatedAt: now,
      deleted: false,
    );
    await _db.into(_db.photos).insert(photo.toCompanion());
    return photo;
  }

  /// Exclusão lógica: nunca remove a linha do banco nem o arquivo em disco.
  Future<void> softDeletePhoto(String id) async {
    await (_db.update(_db.photos)..where((row) => row.id.equals(id))).write(
      PhotosCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  /// Verifica se o arquivo ainda existe antes de exibir a miniatura.
  static bool fileExists(Photo photo) => File(photo.imagePath).existsSync();
}
