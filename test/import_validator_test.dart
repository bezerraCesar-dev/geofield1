import 'package:flutter_test/flutter_test.dart';
import 'package:geofield/models/import/import_field.dart';
import 'package:geofield/models/import/import_preview.dart';
import 'package:geofield/models/import/import_settings.dart';
import 'package:geofield/services/import/coordinate_file_parser.dart';
import 'package:geofield/services/import/crs_transform_service.dart';
import 'package:geofield/services/import/import_validator.dart';

ImportSettings _settings({
  required CoordinateOrder order,
  required String crsCode,
  required String unit,
  required Map<ImportField, int> mapping,
  String delimiter = ',',
  String decimalSeparator = '.',
  bool hasHeader = true,
  bool useSequenceColumn = false,
}) {
  return ImportSettings(
    delimiter: delimiter,
    hasHeader: hasHeader,
    encoding: 'utf8',
    decimalSeparator: decimalSeparator,
    coordinateOrder: order,
    crsCode: crsCode,
    unit: unit,
    useSequenceColumn: useSequenceColumn,
    columnMapping: mapping,
  );
}

void main() {
  final CoordinateFileParser parser = CoordinateFileParser();
  final ImportValidator validator = ImportValidator();
  final CrsTransformService crs = CrsTransformService();

  test('UTM em metros é convertido para WGS84 e respeita a sequência', () {
    final first = crs.fromWgs84(
      crsCode: 'EPSG:32725',
      latitude: 0,
      longitude: -33,
    );
    final second = crs.fromWgs84(
      crsCode: 'EPSG:32725',
      latitude: 0,
      longitude: -33.001,
    );
    final ParsedImportFile file = parser.parse(
      'seq;codigo;y;x;z;qualidade;obs\n'
      '2;B;${first.y.toStringAsFixed(4)};${first.x.toStringAsFixed(4)};12,5;C;Segundo\n'
      '1;A;${second.y.toStringAsFixed(4)};${second.x.toStringAsFixed(4)};10,0;A;Primeiro\n',
      delimiter: ';',
      hasHeader: true,
      decimalSeparator: ',',
      encoding: 'utf8',
    );
    final ImportSettings settings = _settings(
      order: CoordinateOrder.eastNorth,
      crsCode: 'EPSG:32725',
      unit: 'metro',
      delimiter: ';',
      decimalSeparator: ',',
      useSequenceColumn: true,
      mapping: <ImportField, int>{
        ImportField.sequence: 0,
        ImportField.pointCode: 1,
        ImportField.northing: 2,
        ImportField.easting: 3,
        ImportField.elevation: 4,
        ImportField.quality: 5,
        ImportField.description: 6,
      },
    );

    final ImportPreview preview = validator.validate(file, settings);

    expect(preview.hasBlockingGlobalIssue, isFalse);
    expect(preview.importedCount, 2);
    expect(preview.importableRows.first.pointCode, 'A');
    expect(preview.importableRows.first.sequence, 1);
    expect(preview.importableRows.first.elevation, 10);
    expect(preview.importableRows.first.equipmentQuality, 'A');
    expect(preview.importableRows.first.description, 'Primeiro');
    expect(preview.importableRows.first.latitude, closeTo(0, 1e-6));
    expect(preview.importableRows.first.longitude, closeTo(-33.001, 1e-6));
    expect(preview.importableRows.first.originalEasting, isNotNull);
    expect(preview.importableRows.first.originalNorthing, isNotNull);
  });

  test('ordem Longitude/Latitude é interpretada sem heurística', () {
    final ParsedImportFile file = parser.parse(
      '-34.9,-8.05',
      delimiter: ',',
      hasHeader: false,
      decimalSeparator: '.',
      encoding: 'utf8',
    );
    final ImportPreview preview = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.lonLat,
        crsCode: 'EPSG:4326',
        unit: 'grau',
        hasHeader: false,
        mapping: <ImportField, int>{
          ImportField.longitude: 0,
          ImportField.latitude: 1,
        },
      ),
    );

    expect(preview.importedCount, 1);
    expect(preview.importableRows.single.latitude, closeTo(-8.05, 1e-9));
    expect(preview.importableRows.single.longitude, closeTo(-34.9, 1e-9));
    expect(preview.importableRows.single.originalLongitude, -34.9);
    expect(preview.importableRows.single.originalLatitude, -8.05);
  });

  test('duplicados são sinalizados e nenhuma linha é removida', () {
    final ParsedImportFile file = parser.parse(
      'lat,lon,codigo\n-8.05,-34.90,A\n-8.05,-34.90,A\n-8.06,-34.91,B\n',
      delimiter: ',',
      hasHeader: true,
      decimalSeparator: '.',
      encoding: 'utf8',
    );
    final ImportPreview preview = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.latLon,
        crsCode: 'EPSG:4326',
        unit: 'degree',
        mapping: <ImportField, int>{
          ImportField.latitude: 0,
          ImportField.longitude: 1,
          ImportField.pointCode: 2,
        },
      ),
    );

    expect(preview.rows, hasLength(3));
    expect(preview.importedCount, 3);
    expect(
      preview.rows
          .map((row) => row.issues.map((issue) => issue.code))
          .expand((codes) => codes)
          .where((code) => code == 'duplicate_coordinates'),
      hasLength(2),
    );
  });

  test('unidade não suportada, CRS desconhecido e coluna ausente bloqueiam', () {
    final ParsedImportFile file = parser.parse(
      'x,y\n500000,10000000\n',
      delimiter: ',',
      hasHeader: true,
      decimalSeparator: '.',
      encoding: 'utf8',
    );

    final ImportPreview feet = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.eastNorth,
        crsCode: 'EPSG:32725',
        unit: 'foot',
        mapping: <ImportField, int>{
          ImportField.easting: 0,
          ImportField.northing: 1,
        },
      ),
    );
    expect(feet.hasBlockingGlobalIssue, isTrue);
    expect(
      feet.globalIssues.map((issue) => issue.code),
      contains('unsupported_unit'),
    );

    final ImportPreview unknown = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.eastNorth,
        crsCode: 'EPSG:3857',
        unit: 'meter',
        mapping: <ImportField, int>{
          ImportField.easting: 0,
          ImportField.northing: 1,
        },
      ),
    );
    expect(unknown.hasBlockingGlobalIssue, isTrue);
    expect(
      unknown.globalIssues.map((issue) => issue.code),
      contains('unsupported_crs'),
    );

    final ImportPreview missing = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.eastNorth,
        crsCode: 'EPSG:32725',
        unit: 'meter',
        mapping: <ImportField, int>{ImportField.easting: 0},
      ),
    );
    expect(missing.hasBlockingGlobalIssue, isTrue);
    expect(
      missing.globalIssues.map((issue) => issue.code),
      contains('missing_column'),
    );
  });

  test('vértice de fechamento é avisado, mas permanece no preview', () {
    final ParsedImportFile file = parser.parse(
      'seq,lat,lon\n1,-8.05,-34.90\n2,-8.06,-34.91\n3,-8.07,-34.92\n4,-8.05,-34.90\n',
      delimiter: ',',
      hasHeader: true,
      decimalSeparator: '.',
      encoding: 'utf8',
    );
    final ImportPreview preview = validator.validate(
      file,
      _settings(
        order: CoordinateOrder.latLon,
        crsCode: 'EPSG:4326',
        unit: 'degree',
        useSequenceColumn: true,
        mapping: <ImportField, int>{
          ImportField.sequence: 0,
          ImportField.latitude: 1,
          ImportField.longitude: 2,
        },
      ),
    );

    expect(preview.rows, hasLength(4));
    expect(
      preview.rows.any(
        (row) => row.issues.any((issue) => issue.code == 'closing_vertex'),
      ),
      isTrue,
    );
  });
}
