import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:syncable/syncable.dart';

import '../data/app_database.dart';

/// Foto capturada dentro de um levantamento.
///
/// O arquivo fica apenas no dispositivo; o banco guarda somente o caminho.
/// Não há upload para Supabase Storage nesta etapa.
class Photo extends Equatable implements Syncable {
  const Photo({
    required this.id,
    required this.userId,
    required this.surveyId,
    required this.imagePath,
    required this.capturedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
  });

  factory Photo.fromJson(Map<String, dynamic> json) {
    return Photo(
      id: json['id'] as String,
      userId: json['user_id'] as String?,
      surveyId: json['survey_id'] as String,
      imagePath: json['image_path'] as String,
      capturedAt: _parseDate(json['captured_at']),
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      deleted: json['deleted'] as bool? ?? false,
    );
  }

  @override
  final String id;
  @override
  final String? userId;
  final String surveyId;
  final String imagePath;
  final DateTime capturedAt;
  final DateTime createdAt;
  @override
  final DateTime updatedAt;
  @override
  final bool deleted;

  @override
  List<Object?> get props => [
        id,
        userId,
        surveyId,
        imagePath,
        capturedAt,
        createdAt,
        updatedAt,
        deleted,
      ];

  @override
  bool get stringify => true;

  /// Chaves em snake_case para corresponder ao schema do Supabase.
  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'survey_id': surveyId,
        'image_path': imagePath,
        'captured_at': capturedAt.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'deleted': deleted,
      };

  @override
  UpdateCompanion<Photo> toCompanion() {
    return PhotosCompanion.insert(
      id: Value(id),
      userId: Value(userId),
      surveyId: surveyId,
      imagePath: imagePath,
      capturedAt: capturedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deleted: Value(deleted),
    );
  }
}

DateTime _parseDate(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value is String) return DateTime.parse(value).toUtc();
  throw FormatException('Data inválida recebida do backend.', value);
}
