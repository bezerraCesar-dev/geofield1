import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:syncable/syncable.dart';

import '../data/app_database.dart';

/// Anotação de campo vinculada a um levantamento.
///
/// A exclusão é lógica via [deleted], nunca física.
class Note extends Equatable implements Syncable {
  const Note({
    required this.id,
    required this.userId,
    required this.surveyId,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
  });

  factory Note.fromJson(Map<String, dynamic> json) {
    return Note(
      id: json['id'] as String,
      userId: json['user_id'] as String?,
      surveyId: json['survey_id'] as String,
      title: json['title'] as String,
      body: json['body'] as String,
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
  final String title;
  final String body;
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
        title,
        body,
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
        'title': title,
        'body': body,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'deleted': deleted,
      };

  @override
  UpdateCompanion<Note> toCompanion() {
    return NotesCompanion.insert(
      id: Value(id),
      userId: Value(userId),
      surveyId: surveyId,
      title: title,
      body: body,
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
