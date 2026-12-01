import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geofield/models/import/import_field.dart';
import 'package:geofield/services/import/coordinate_file_parser.dart';

Uint8List _bytes(String content) => Uint8List.fromList(utf8.encode(content));

void main() {
  final CoordinateFileParser parser = CoordinateFileParser();

  test('detecta sep=, delimitador, cabeçalho e decimal por vírgula', () {
    final ImportDetection detection = parser.detect(
      _bytes('sep=;\nseq;codigo;y;x;z;qualidade\n1;A;-8,05;-34,90;12,3;1\n'),
    );

    expect(detection.delimiter, ';');
    expect(detection.hasHeader, isTrue);
    expect(detection.decimalSeparator, ',');
    expect(detection.encoding, 'utf8');
    expect(
      detection.issues.any((issue) => issue.code == 'sep_directive'),
      isTrue,
    );
  });

  test('lê TAB sem cabeçalho preservando o número da linha', () {
    final ParsedImportFile parsed = parser.parse(
      '-8.05\t-34.90\tA\t10.0',
      delimiter: '\t',
      hasHeader: false,
      decimalSeparator: '.',
      encoding: 'utf8',
    );

    expect(parsed.headers, isEmpty);
    expect(parsed.rows, hasLength(1));
    expect(parsed.rows.single.rowNumber, 1);
    expect(parsed.rows.single.cells, <String>['-8.05', '-34.90', 'A', '10.0']);
    expect(
      parsed.issues.where((issue) => issue.isError || issue.isWarning),
      isEmpty,
    );
  });

  test('sep= é ignorado como linha de dados e a linha original é mantida', () {
    final ParsedImportFile parsed = parser.parse(
      'sep=;\ncodigo;y;x\n"A;1";-8,05;-34,90',
      delimiter: ';',
      hasHeader: true,
      decimalSeparator: ',',
      encoding: 'utf8',
    );

    expect(parsed.headers, <String>['codigo', 'y', 'x']);
    expect(parsed.rows.single.rowNumber, 3);
    expect(parsed.rows.single.cells, <String>['A;1', '-8,05', '-34,90']);
  });

  test('aliases reconhecem cabeçalhos em português e inglês', () {
    final Map<ImportField, int> mapping = CoordinateFileParser.suggestMapping(
      <String>['Seq', 'Código', 'Northing', 'Easting', 'Elevação', 'Qualidade'],
    );

    expect(mapping[ImportField.sequence], 0);
    expect(mapping[ImportField.pointCode], 1);
    expect(mapping[ImportField.northing], 2);
    expect(mapping[ImportField.easting], 3);
    expect(mapping[ImportField.elevation], 4);
    expect(mapping[ImportField.quality], 5);
  });

  test(
    'conversão numérica respeita o decimal confirmado e sinaliza ambiguidade',
    () {
      final NumericParse comma = CoordinateFileParser.parseNumber(
        '-34,900',
        ',',
      );
      expect(comma.value, closeTo(-34.9, 1e-12));
      expect(comma.ambiguous, isFalse);

      final NumericParse foreign = CoordinateFileParser.parseNumber(
        '-34.900',
        ',',
      );
      expect(foreign.ambiguous, isTrue);

      final NumericParse grouped = CoordinateFileParser.parseNumber(
        '1.234,56',
        ',',
      );
      expect(grouped.value, closeTo(1234.56, 1e-12));
      expect(grouped.ambiguous, isFalse);

      final NumericParse dot = CoordinateFileParser.parseNumber('-34.900', '.');
      expect(dot.value, closeTo(-34.9, 1e-12));

      final NumericParse invalid = CoordinateFileParser.parseNumber('abc', '.');
      expect(invalid.isValid, isFalse);
      expect(invalid.errorCode, 'invalid_number');
    },
  );

  test('arquivo vazio é detectado antes do processamento', () {
    final ImportDetection detection = parser.detect(_bytes(''));
    expect(detection.issues.any((issue) => issue.code == 'empty_file'), isTrue);
  });

  test('decodeAndDetect devolve conteúdo e detecção em uma única leitura', () {
    final Uint8List bytes = Uint8List.fromList(
      latin1.encode('codigo;y;x\nAç;-8,05;-34,90\n'),
    );

    final DecodedImportFile decoded = parser.decodeAndDetect(
      bytes,
      requestedEncoding: 'latin1',
    );

    expect(decoded.detection.encoding, 'latin1');
    expect(decoded.detection.delimiter, ';');
    expect(decoded.detection.decimalSeparator, ',');
    expect(decoded.content, contains('Aç'));
  });
}
