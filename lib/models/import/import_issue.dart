import 'package:equatable/equatable.dart';

/// Classificação de um problema encontrado durante a importação.
enum ImportIssueLevel {
  error,
  warning,
  info,
}

extension ImportIssueLevelLabel on ImportIssueLevel {
  String get label => switch (this) {
        ImportIssueLevel.error => 'Erro',
        ImportIssueLevel.warning => 'Aviso',
        ImportIssueLevel.info => 'Informação',
      };
}

/// Um erro, aviso ou informação associado ao arquivo ou a uma linha.
class ImportIssue extends Equatable {
  const ImportIssue({
    required this.level,
    required this.code,
    required this.message,
    this.row,
    this.field,
  });

  final ImportIssueLevel level;
  final String code;
  final String message;

  /// Número da linha no arquivo original, quando aplicável.
  final int? row;

  /// Nome lógico do campo, quando aplicável.
  final String? field;

  bool get isError => level == ImportIssueLevel.error;
  bool get isWarning => level == ImportIssueLevel.warning;

  @override
  List<Object?> get props => <Object?>[level, code, message, row, field];
}
