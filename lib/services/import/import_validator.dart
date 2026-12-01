import '../../models/import/import_field.dart';
import '../../models/import/import_issue.dart';
import '../../models/import/import_preview.dart';
import '../../models/import/import_settings.dart';
import 'coordinate_file_parser.dart';
import 'crs_catalog.dart';
import 'crs_transform_service.dart';

/// Interpreta linhas já lidas, aplica as confirmações do usuário e classifica
/// problemas sem remover nenhum dado automaticamente.
class ImportValidator {
  ImportValidator({CrsTransformService? crsService})
      : _crsService = crsService ?? CrsTransformService();

  final CrsTransformService _crsService;

  static const Set<String> _meterUnits = <String>{
    'm',
    'meter',
    'meters',
    'metro',
    'metros',
  };
  static const Set<String> _degreeUnits = <String>{
    'degree',
    'degrees',
    'grau',
    'graus',
  };

  ImportPreview validate(ParsedImportFile file, ImportSettings settings) {
    final List<ImportIssue> globalIssues = <ImportIssue>[
      ...file.issues,
    ];
    _validateSettings(settings, globalIssues);

    final Set<ImportField> required = _requiredFields(settings);
    for (final ImportField field in required) {
      if (!settings.columnMapping.containsKey(field)) {
        globalIssues.add(
          ImportIssue(
            level: ImportIssueLevel.error,
            code: 'missing_column',
            message: 'Selecione a coluna: ${field.label}.',
            field: field.name,
          ),
        );
      }
    }

    final List<InterpretedImportPoint> rows = <InterpretedImportPoint>[];
    for (final RawImportRow raw in file.rows) {
      rows.add(_interpretRow(raw, settings));
    }

    _markDuplicates(rows);
    _markClosingVertex(rows);

    if (settings.useSequenceColumn) {
      final Set<int> sequences = <int>{};
      for (final InterpretedImportPoint row in rows) {
        final int? sequence = row.sequence;
        if (sequence == null) continue;
        if (!sequences.add(sequence)) {
          final int index =
              rows.indexWhere((item) => item.sourceRow == row.sourceRow);
          if (index < 0) continue;
          final InterpretedImportPoint current = rows[index];
          rows[index] = current.copyWithIssues(<ImportIssue>[
            ...current.issues,
            const ImportIssue(
              level: ImportIssueLevel.warning,
              code: 'duplicate_sequence',
              message: 'Sequência repetida; a ordem original será usada como desempate.',
            ),
          ]);
        }
      }
    }

    globalIssues.add(
      const ImportIssue(
        level: ImportIssueLevel.info,
        code: 'optional_fields',
        message: 'Campos opcionais ausentes não foram preenchidos automaticamente.',
      ),
    );

    return ImportPreview(
      settings: settings,
      rows: List<InterpretedImportPoint>.unmodifiable(rows),
      globalIssues: List<ImportIssue>.unmodifiable(globalIssues),
    );
  }

  void _validateSettings(ImportSettings settings, List<ImportIssue> issues) {
    final CrsInfo? info = CrsCatalog.find(settings.crsCode);
    if (info == null) {
      issues.add(
        ImportIssue(
          level: ImportIssueLevel.error,
          code: 'unsupported_crs',
          message: 'CRS ${settings.crsCode} não é suportado nesta versão.',
        ),
      );
      return;
    }
    if (info.isProjected != settings.coordinateOrder.isProjected) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'crs_order_mismatch',
          message: 'O CRS selecionado não corresponde à ordem de coordenadas.',
        ),
      );
    }
    if (settings.coordinateOrder.isProjected &&
        !_meterUnits.contains(settings.unit.toLowerCase())) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'unsupported_unit',
          message: 'Use metros em coordenadas projetadas. Pés não são convertidos.',
        ),
      );
    }
    if (settings.coordinateOrder.isGeographic &&
        !_degreeUnits.contains(settings.unit.toLowerCase()) &&
        !_meterUnits.contains(settings.unit.toLowerCase())) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'unsupported_unit',
          message: 'Unidade não reconhecida para coordenadas geográficas.',
        ),
      );
    }
    if (info.utmZone != null &&
        (settings.utmZone != null && settings.utmZone != info.utmZone)) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.warning,
          code: 'zone_mismatch',
          message: 'O fuso informado difere do fuso do EPSG selecionado; o EPSG prevalece.',
        ),
      );
    }
  }

  Set<ImportField> _requiredFields(ImportSettings settings) {
    if (settings.coordinateOrder == CoordinateOrder.eastNorth ||
        settings.coordinateOrder == CoordinateOrder.northEast) {
      return <ImportField>{ImportField.easting, ImportField.northing};
    }
    return <ImportField>{ImportField.latitude, ImportField.longitude};
  }

  InterpretedImportPoint _interpretRow(
    RawImportRow raw,
    ImportSettings settings,
  ) {
    final List<ImportIssue> issues = <ImportIssue>[];
    String? cell(ImportField field) {
      final int? index = settings.columnMapping[field];
      if (index == null || index < 0 || index >= raw.cells.length) return null;
      final String value = raw.cells[index].trim();
      return value.isEmpty ? null : value;
    }

    double? number(ImportField field, {required bool required}) {
      final String? text = cell(field);
      if (text == null) {
        if (required) {
          issues.add(
            ImportIssue(
              level: ImportIssueLevel.error,
              code: 'missing_coordinate',
              row: raw.rowNumber,
              message: 'Falta a coordenada ${field.label}.',
              field: field.name,
            ),
          );
        }
        return null;
      }
      final NumericParse parsed =
          CoordinateFileParser.parseNumber(text, settings.decimalSeparator);
      if (!parsed.isValid) {
        issues.add(
          ImportIssue(
            level: ImportIssueLevel.error,
            code: parsed.errorCode ?? 'invalid_number',
            row: raw.rowNumber,
            message: 'Valor numérico inválido em ${field.label}: $text',
            field: field.name,
          ),
        );
      } else if (parsed.ambiguous) {
        issues.add(
          ImportIssue(
            level: ImportIssueLevel.warning,
            code: 'decimal_separator_ambiguous',
            row: raw.rowNumber,
            message: 'Separador decimal ambíguo em $text; usou o valor confirmado.',
            field: field.name,
          ),
        );
      }
      return parsed.value;
    }

    final double? easting = number(ImportField.easting, required: false);
    final double? northing = number(ImportField.northing, required: false);
    final double? latitude = number(ImportField.latitude, required: false);
    final double? longitude = number(ImportField.longitude, required: false);

    final bool projected = settings.coordinateOrder.isProjected;
    final double? x = projected ? easting : longitude;
    final double? y = projected ? northing : latitude;
    if (x == null || y == null) {
      final ImportField missing = projected
          ? (x == null ? ImportField.easting : ImportField.northing)
          : (x == null ? ImportField.longitude : ImportField.latitude);
      issues.add(
        ImportIssue(
          level: ImportIssueLevel.error,
          code: 'missing_coordinate',
          row: raw.rowNumber,
          message: 'Falta a coordenada ${missing.label}.',
          field: missing.name,
        ),
      );
    }

    Wgs84Coordinate? converted;
    if (x != null && y != null && !issues.any((i) => i.isError)) {
      try {
        converted = _crsService.toWgs84(
          crsCode: settings.crsCode,
          x: x,
          y: y,
        );
      } catch (error) {
        issues.add(
          ImportIssue(
            level: ImportIssueLevel.error,
            code: 'crs_transform',
            row: raw.rowNumber,
            message: error.toString(),
          ),
        );
      }
    }

    final NumericParse elevation = _optionalNumber(
      cell(ImportField.elevation),
      settings.decimalSeparator,
    );
    final NumericParse accuracy = _optionalNumber(
      cell(ImportField.accuracy),
      settings.decimalSeparator,
    );
    if (elevation.errorCode != null) {
      issues.add(
        ImportIssue(
          level: ImportIssueLevel.warning,
          code: elevation.errorCode!,
          row: raw.rowNumber,
          message: 'Elevação ignorada por ser inválida.',
          field: ImportField.elevation.name,
        ),
      );
    }
    if (accuracy.errorCode != null) {
      issues.add(
        ImportIssue(
          level: ImportIssueLevel.warning,
          code: accuracy.errorCode!,
          row: raw.rowNumber,
          message: 'Precisão declarada ignorada por ser inválida.',
          field: ImportField.accuracy.name,
        ),
      );
    }

    int? sequence;
    if (settings.useSequenceColumn) {
      final NumericParse parsedSequence = _optionalNumber(
        cell(ImportField.sequence),
        settings.decimalSeparator,
      );
      if (parsedSequence.value != null) {
        sequence = parsedSequence.value!.toInt();
      } else if (cell(ImportField.sequence) != null) {
        issues.add(
          ImportIssue(
            level: ImportIssueLevel.warning,
            code: 'invalid_sequence',
            row: raw.rowNumber,
            message: 'Sequência inválida; será usada a ordem original da linha.',
            field: ImportField.sequence.name,
          ),
        );
      }
    }

    return InterpretedImportPoint(
      sourceRow: raw.rowNumber,
      sequence: sequence,
      pointCode: cell(ImportField.pointCode),
      pointId: cell(ImportField.pointId),
      description: cell(ImportField.description),
      elevation: elevation.value,
      originalLatitude: projected ? null : y,
      originalLongitude: projected ? null : x,
      originalEasting: projected ? x : null,
      originalNorthing: projected ? y : null,
      latitude: converted?.latitude,
      longitude: converted?.longitude,
      equipmentAccuracy: accuracy.value,
      equipmentQuality: cell(ImportField.quality),
      issues: List<ImportIssue>.unmodifiable(issues),
    );
  }

  NumericParse _optionalNumber(String? text, String decimalSeparator) {
    if (text == null) return const NumericParse();
    return CoordinateFileParser.parseNumber(text, decimalSeparator);
  }

  void _markDuplicates(List<InterpretedImportPoint> rows) {
    final Map<String, List<InterpretedImportPoint>> coordinates =
        <String, List<InterpretedImportPoint>>{};
    final Map<String, List<InterpretedImportPoint>> codes =
        <String, List<InterpretedImportPoint>>{};

    for (final InterpretedImportPoint row in rows) {
      if (!row.hasCoordinates) continue;
      final String key = '${row.originalX?.toStringAsFixed(9)};'
          '${row.originalY?.toStringAsFixed(9)}';
      coordinates.putIfAbsent(key, () => <InterpretedImportPoint>[]).add(row);
      final String? code = row.pointCode?.trim().toLowerCase();
      if (code != null && code.isNotEmpty) {
        codes.putIfAbsent(code, () => <InterpretedImportPoint>[]).add(row);
      }
    }

    for (final List<InterpretedImportPoint> group in coordinates.values) {
      if (group.length < 2) continue;
      for (final InterpretedImportPoint row in group) {
        _addWarning(
          rows,
          row,
          'duplicate_coordinates',
          'Coordenada repetida no arquivo; nenhum ponto foi removido automaticamente.',
        );
      }
    }
    for (final List<InterpretedImportPoint> group in codes.values) {
      if (group.length < 2) continue;
      for (final InterpretedImportPoint row in group) {
        _addWarning(
          rows,
          row,
          'duplicate_code',
          'Código de ponto repetido; nenhum ponto foi removido automaticamente.',
        );
      }
    }
  }

  void _markClosingVertex(List<InterpretedImportPoint> rows) {
    final List<InterpretedImportPoint> withCoordinates = rows
        .where((InterpretedImportPoint row) => row.hasCoordinates)
        .toList(growable: false)
      ..sort(
        (a, b) => a.effectiveSequence.compareTo(b.effectiveSequence),
      );
    if (withCoordinates.length < 3) return;
    final InterpretedImportPoint first = withCoordinates.first;
    final InterpretedImportPoint last = withCoordinates.last;
    if (first.originalX != null &&
        last.originalX != null &&
        (first.originalX! - last.originalX!).abs() < 1e-9 &&
        (first.originalY! - last.originalY!).abs() < 1e-9) {
      _addWarning(
        rows,
        last,
        'closing_vertex',
        'O último vértice repete o primeiro; ele não será contado duas vezes.',
      );
    }
  }

  void _addWarning(
    List<InterpretedImportPoint> rows,
    InterpretedImportPoint row,
    String code,
    String message,
  ) {
    final int index =
        rows.indexWhere((item) => item.sourceRow == row.sourceRow);
    if (index < 0) return;
    final InterpretedImportPoint current = rows[index];
    final ImportIssue issue = ImportIssue(
      level: ImportIssueLevel.warning,
      code: code,
      row: row.sourceRow,
      message: message,
    );
    rows[index] = current.copyWithIssues(<ImportIssue>[
      ...current.issues,
      issue,
    ]);
  }
}

/// Extensões locais para evitar duplicar a lógica de origem das coordenadas.
extension _OriginalCoordinate on InterpretedImportPoint {
  double? get originalX => originalEasting ?? originalLongitude;
  double? get originalY => originalNorthing ?? originalLatitude;
}
