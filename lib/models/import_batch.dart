import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:syncable/syncable.dart';

import '../data/app_database.dart';

/// Lote de importação de coordenadas profissionais.
///
/// Guarda metadados e parâmetros confirmados. O arquivo original fica apenas no
/// dispositivo; o caminho salvo é relativo ao diretório de importações do app.
class ImportBatch extends Equatable implements Syncable {
  const ImportBatch({
    required this.id,
    required this.userId,
    required this.surveyId,
    required this.fileName,
    required this.fileExtension,
    required this.storedFilePath,
    required this.settingsJson,
    required this.importedCount,
    required this.skippedCount,
    required this.warningCount,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
  });

  factory ImportBatch.fromJson(Map<String, dynamic> json) {
    return ImportBatch(
      id: json['id'] as String,
      userId: json['user_id'] as String?,
      surveyId: json['survey_id'] as String,
      fileName: json['file_name'] as String,
      fileExtension: json['file_extension'] as String,
      storedFilePath: json['stored_file_path'] as String,
      settingsJson: json['settings_json'] as String,
      importedCount: _parseInt(json['imported_count']),
      skippedCount: _parseInt(json['skipped_count']),
      warningCount: _parseInt(json['warning_count']),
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
  final String fileName;
  final String fileExtension;
  final String storedFilePath;
  final String settingsJson;
  final int importedCount;
  final int skippedCount;
  final int warningCount;
  final DateTime createdAt;
  @override
  final DateTime updatedAt;
  @override
  final bool deleted;

  @override
  List<Object?> get props => <Object?>[
        id,
        userId,
        surveyId,
        fileName,
        fileExtension,
        storedFilePath,
        settingsJson,
        importedCount,
        skippedCount,
        warningCount,
        createdAt,
        updatedAt,
        deleted,
      ];

  @override
  bool get stringify => true;

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'user_id': userId,
        'survey_id': surveyId,
        'file_name': fileName,
        'file_extension': fileExtension,
        'stored_file_path': storedFilePath,
        'settings_json': settingsJson,
        'imported_count': importedCount,
        'skipped_count': skippedCount,
        'warning_count': warningCount,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'deleted': deleted,
      };

  @override
  UpdateCompanion<ImportBatch> toCompanion() {
    return ImportBatchesCompanion.insert(
      id: Value(id),
      userId: Value(userId),
      surveyId: surveyId,
      fileName: fileName,
      fileExtension: fileExtension,
      storedFilePath: storedFilePath,
      settingsJson: settingsJson,
      importedCount: importedCount,
      skippedCount: skippedCount,
      warningCount: warningCount,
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

int _parseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.parse(value);
  throw FormatException('Inteiro inválido recebido do backend.', value);
}
