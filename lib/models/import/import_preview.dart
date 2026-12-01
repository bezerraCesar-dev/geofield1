import 'package:equatable/equatable.dart';

import 'import_issue.dart';
import 'import_settings.dart';

/// Linha lida do arquivo, antes de qualquer interpretação.
class RawImportRow extends Equatable {
  const RawImportRow({required this.rowNumber, required this.cells});

  final int rowNumber;
  final List<String> cells;

  @override
  List<Object?> get props => <Object?>[rowNumber, cells];
}

/// Linha já interpretada, validada e convertida para WGS84 quando aplicável.
///
/// As coordenadas originais são preservadas para rastreabilidade e cálculo
/// planar; [latitude]/[longitude] são sempre WGS84 para mapa e sincronização.
class InterpretedImportPoint extends Equatable {
  const InterpretedImportPoint({
    required this.sourceRow,
    required this.sequence,
    this.pointCode,
    this.pointId,
    this.description,
    this.elevation,
    this.originalLatitude,
    this.originalLongitude,
    this.originalEasting,
    this.originalNorthing,
    this.latitude,
    this.longitude,
    this.equipmentAccuracy,
    this.equipmentQuality,
    this.issues = const <ImportIssue>[],
    this.excluded = false,
  });

  final int sourceRow;
  final int? sequence;
  final String? pointCode;
  final String? pointId;
  final String? description;
  final double? elevation;
  final double? originalLatitude;
  final double? originalLongitude;
  final double? originalEasting;
  final double? originalNorthing;
  final double? latitude;
  final double? longitude;
  final double? equipmentAccuracy;
  final String? equipmentQuality;
  final List<ImportIssue> issues;
  final bool excluded;

  bool get hasError => issues.any((ImportIssue issue) => issue.isError);
  bool get hasWarning => issues.any((ImportIssue issue) => issue.isWarning);
  bool get hasCoordinates => latitude != null && longitude != null;
  bool get isImportable => !excluded && !hasError && hasCoordinates;

  /// Ordem efetiva do vértice: sequência confirmada ou linha do arquivo.
  int get effectiveSequence => sequence ?? sourceRow;

  InterpretedImportPoint copyWith({bool? excluded, List<ImportIssue>? issues}) {
    return InterpretedImportPoint(
      sourceRow: sourceRow,
      sequence: sequence,
      pointCode: pointCode,
      pointId: pointId,
      description: description,
      elevation: elevation,
      originalLatitude: originalLatitude,
      originalLongitude: originalLongitude,
      originalEasting: originalEasting,
      originalNorthing: originalNorthing,
      latitude: latitude,
      longitude: longitude,
      equipmentAccuracy: equipmentAccuracy,
      equipmentQuality: equipmentQuality,
      issues: issues ?? this.issues,
      excluded: excluded ?? this.excluded,
    );
  }

  InterpretedImportPoint copyWithIssues(List<ImportIssue> nextIssues) =>
      copyWith(issues: nextIssues);

  @override
  List<Object?> get props => <Object?>[
    sourceRow,
    sequence,
    pointCode,
    pointId,
    description,
    elevation,
    originalLatitude,
    originalLongitude,
    originalEasting,
    originalNorthing,
    latitude,
    longitude,
    equipmentAccuracy,
    equipmentQuality,
    issues,
    excluded,
  ];
}

/// Resultado da interpretação e validação, exibido antes da confirmação.
class ImportPreview extends Equatable {
  ImportPreview({
    required this.settings,
    required this.rows,
    this.globalIssues = const <ImportIssue>[],
  }) {
    _importableRows = _sortedImportable(rows);
    _importedCount = _importableRows.length;
    _warningCount = rows
        .where((InterpretedImportPoint row) => row.hasWarning && !row.excluded)
        .length;
  }

  final ImportSettings settings;
  final List<InterpretedImportPoint> rows;
  final List<ImportIssue> globalIssues;

  late final List<InterpretedImportPoint> _importableRows;
  late final int _importedCount;
  late final int _warningCount;

  List<InterpretedImportPoint> get importableRows => _importableRows;

  int get importedCount => _importedCount;
  int get skippedCount => rows.length - _importedCount;
  int get warningCount => _warningCount;

  static List<InterpretedImportPoint> _sortedImportable(
    List<InterpretedImportPoint> rows,
  ) {
    final List<InterpretedImportPoint> importable = rows
        .where((InterpretedImportPoint row) => row.isImportable)
        .toList(growable: false);
    importable.sort(
      (InterpretedImportPoint a, InterpretedImportPoint b) =>
          a.effectiveSequence.compareTo(b.effectiveSequence),
    );
    return importable;
  }

  bool get hasBlockingGlobalIssue =>
      globalIssues.any((ImportIssue issue) => issue.isError);

  ImportPreview withRowExcluded(int sourceRow, bool excluded) {
    return ImportPreview(
      settings: settings,
      globalIssues: globalIssues,
      rows: rows
          .map(
            (InterpretedImportPoint row) => row.sourceRow == sourceRow
                ? row.copyWith(excluded: excluded)
                : row,
          )
          .toList(growable: false),
    );
  }

  @override
  List<Object?> get props => <Object?>[settings, rows, globalIssues];
}

/// Resumo exibido após a gravação confirmada.
class ImportResult extends Equatable {
  const ImportResult({
    required this.batchId,
    required this.surveyId,
    required this.importedCount,
    required this.skippedCount,
    required this.warningCount,
    this.issues = const <ImportIssue>[],
  });

  final String batchId;
  final String surveyId;
  final int importedCount;
  final int skippedCount;
  final int warningCount;
  final List<ImportIssue> issues;

  @override
  List<Object?> get props => <Object?>[
    batchId,
    surveyId,
    importedCount,
    skippedCount,
    warningCount,
    issues,
  ];
}
