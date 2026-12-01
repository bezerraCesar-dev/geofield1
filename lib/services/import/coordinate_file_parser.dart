import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

import '../../models/import/import_field.dart';
import '../../models/import/import_issue.dart';
import '../../models/import/import_preview.dart';

/// Sugestões descobertas no arquivo. Nada aqui é aplicado sem confirmação.
class ImportDetection {
  const ImportDetection({
    required this.delimiter,
    required this.hasHeader,
    required this.encoding,
    required this.decimalSeparator,
    required this.issues,
  });

  final String delimiter;
  final bool hasHeader;
  final String encoding;
  final String decimalSeparator;
  final List<ImportIssue> issues;
}

/// Resultado da leitura estrutural, sem interpretar CRS ou coordenadas.
class ParsedImportFile {
  const ParsedImportFile({
    required this.headers,
    required this.rows,
    required this.issues,
  });

  final List<String> headers;
  final List<RawImportRow> rows;
  final List<ImportIssue> issues;
}

/// Conteúdo decodificado uma única vez, junto com a detecção automática.
class DecodedImportFile {
  const DecodedImportFile({required this.detection, required this.content});

  final ImportDetection detection;
  final String content;
}

class NumericParse {
  const NumericParse({this.value, this.ambiguous = false, this.errorCode});

  final double? value;
  final bool ambiguous;
  final String? errorCode;

  bool get isValid => value != null && errorCode == null;
}

/// Leitura e parsing de CSV/TXT.
///
/// O parser não decide CRS, ordem das coordenadas nem unidade: ele apenas
/// converte bytes em células e números, mantendo todo o conteúdo original.
class CoordinateFileParser {
  CoordinateFileParser({this.decoder});

  final CsvDecoder? decoder;

  static const List<String> supportedExtensions = <String>['csv', 'txt', 'asc'];
  static const List<String> candidateDelimiters = <String>[',', ';', '\t', '|'];

  static const Map<ImportField, List<String>> aliases =
      <ImportField, List<String>>{
        ImportField.easting: <String>[
          'este',
          'leste',
          'easting',
          'x',
          'utm_e',
          'utme',
          'coordenada x',
        ],
        ImportField.northing: <String>[
          'norte',
          'northing',
          'y',
          'utm_n',
          'utmn',
          'coordenada y',
        ],
        ImportField.latitude: <String>['lat', 'latitude'],
        ImportField.longitude: <String>['lon', 'lng', 'long', 'longitude'],
        ImportField.elevation: <String>[
          'z',
          'cota',
          'elevacao',
          'elevação',
          'elevation',
          'altura',
        ],
        ImportField.pointCode: <String>[
          'codigo',
          'código',
          'code',
          'point_code',
          'cod_ponto',
        ],
        ImportField.pointId: <String>[
          'id',
          'ponto',
          'point_id',
          'identificador',
          'numero',
          'número',
        ],
        ImportField.sequence: <String>[
          'seq',
          'ordem',
          'sequence',
          'sequencia',
          'sequência',
          'vertice',
          'vértice',
        ],
        ImportField.description: <String>[
          'descricao',
          'descrição',
          'description',
          'obs',
          'observacao',
          'observação',
        ],
        ImportField.accuracy: <String>[
          'precisao',
          'precisão',
          'accuracy',
          'acuracia',
          'acurácia',
        ],
        ImportField.quality: <String>[
          'qualidade',
          'quality',
          'classe',
          'classification',
        ],
      };

  /// Decodifica bytes com BOM UTF-8 e fallback para Latin-1.
  String decode(Uint8List bytes, {String encoding = 'auto'}) {
    if (encoding == 'auto') return _decodeAuto(bytes).content;
    if (bytes.isEmpty) return '';
    final bool hasBom = _hasUtf8Bom(bytes);
    final Uint8List payload = hasBom && encoding != 'latin1'
        ? bytes.sublist(3)
        : bytes;
    if (encoding == 'latin1') return latin1.decode(payload);
    try {
      return utf8.decode(payload);
    } on FormatException {
      return latin1.decode(payload);
    }
  }

  /// Lê o arquivo uma vez e já entrega o conteúdo que a validação vai usar.
  ///
  /// Quando o encoding confirmado é o mesmo detectado, o texto é reaproveitado.
  DecodedImportFile decodeAndDetect(
    Uint8List bytes, {
    String? requestedEncoding,
  }) {
    final ({String content, String encoding}) decoded = _decodeAuto(bytes);
    final ImportDetection detection = detectFromContent(
      decoded.content,
      encoding: decoded.encoding,
    );
    final bool reuse =
        requestedEncoding == null ||
        requestedEncoding == 'auto' ||
        requestedEncoding == decoded.encoding;
    return DecodedImportFile(
      detection: detection,
      content: reuse
          ? decoded.content
          : decode(bytes, encoding: requestedEncoding),
    );
  }

  /// Detecta delimitador, cabeçalho, encoding e decimal apenas como sugestão.
  ImportDetection detect(Uint8List bytes) => decodeAndDetect(bytes).detection;

  ImportDetection detectFromContent(
    String content, {
    required String encoding,
  }) {
    final List<ImportIssue> issues = <ImportIssue>[];
    final String raw = content;
    if (raw.trim().isEmpty) {
      return ImportDetection(
        delimiter: ',',
        hasHeader: true,
        encoding: encoding,
        decimalSeparator: '.',
        issues: <ImportIssue>[
          const ImportIssue(
            level: ImportIssueLevel.error,
            code: 'empty_file',
            message: 'O arquivo está vazio.',
          ),
        ],
      );
    }

    final String clean = _removeSepDirective(_stripBom(raw));
    final String delimiter = detectDelimiter(clean);
    final List<List<String>> preview = _rawRows(
      clean,
      delimiter,
    ).take(20).toList();
    final bool hasHeader = _looksLikeHeader(preview);
    final String decimalSeparator = _detectDecimalSeparator(preview);

    if (_hasSepDirective(raw)) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.info,
          code: 'sep_directive',
          message: 'O arquivo indica o delimitador com uma linha sep=.',
        ),
      );
    }
    issues.add(
      ImportIssue(
        level: ImportIssueLevel.info,
        code: 'detection_only',
        message: 'Confirme delimitador, cabeçalho e separador decimal.',
      ),
    );

    return ImportDetection(
      delimiter: delimiter,
      hasHeader: hasHeader,
      encoding: encoding,
      decimalSeparator: decimalSeparator,
      issues: issues,
    );
  }

  String detectDelimiter(String content) {
    final String clean = _removeSepDirective(_stripBom(content));
    final String sep = _sepDirective(clean);
    if (sep.isNotEmpty) return sep;

    final List<String> lines = const LineSplitter()
        .convert(clean)
        .where((String line) => line.trim().isNotEmpty)
        .take(20)
        .toList(growable: false);
    if (lines.isEmpty) return ',';

    String best = ',';
    int bestScore = -1;
    for (final String delimiter in candidateDelimiters) {
      final List<int> counts = lines
          .map((String line) => _countOutsideQuotes(line, delimiter))
          .toList(growable: false);
      if (!counts.any((int count) => count > 0)) continue;
      final int mostCommon = counts.isEmpty
          ? 0
          : counts.fold<int>(
              0,
              (int max, int count) => count > max ? count : max,
            );
      final int consistent = counts.where((int c) => c == mostCommon).length;
      final int score = mostCommon * 10 + consistent;
      if (score > bestScore) {
        bestScore = score;
        best = delimiter;
      }
    }
    return best;
  }

  /// Converte o conteúdo confirmado em linhas brutas.
  ParsedImportFile parse(
    String content, {
    required String delimiter,
    required bool hasHeader,
    required String decimalSeparator,
    required String encoding,
  }) {
    final List<ImportIssue> issues = <ImportIssue>[];
    // `content` já vem decodificado pela camada de seleção de arquivo, usando
    // o encoding confirmado. Aqui não há segunda decodificação.
    String clean = _stripBom(content);
    issues.add(
      ImportIssue(
        level: ImportIssueLevel.info,
        code: 'encoding',
        message: 'Arquivo lido como ${encoding.toUpperCase()}.',
      ),
    );
    final int skippedLines = _hasSepDirective(clean) ? 1 : 0;
    clean = _removeSepDirective(clean);
    if (clean.trim().isEmpty) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'empty_file',
          message: 'O arquivo não contém linhas de coordenadas.',
        ),
      );
      return ParsedImportFile(
        headers: const <String>[],
        rows: const <RawImportRow>[],
        issues: issues,
      );
    }

    final CsvDecoder csvDecoder =
        decoder ??
        CsvDecoder(
          fieldDelimiter: delimiter,
          dynamicTyping: false,
          skipEmptyLines: true,
        );
    final List<List<dynamic>> decoded = csvDecoder.convert(clean);
    final List<String> headers = <String>[];
    final List<RawImportRow> rows = <RawImportRow>[];
    int expectedWidth = 0;
    int physicalLine = 0;

    for (int index = 0; index < decoded.length; index++) {
      physicalLine = index + 1 + skippedLines;
      final List<String> cells = decoded[index]
          .map((dynamic cell) => cell?.toString().trim() ?? '')
          .toList(growable: false);
      if (cells.every((String cell) => cell.isEmpty)) continue;

      if (hasHeader && index == 0) {
        headers.addAll(cells);
        expectedWidth = cells.length;
        continue;
      }
      if (!hasHeader && expectedWidth == 0 && cells.isNotEmpty) {
        expectedWidth = cells.length;
      }
      if (expectedWidth > 0 && cells.length != expectedWidth) {
        issues.add(
          ImportIssue(
            level: ImportIssueLevel.warning,
            code: 'row_width',
            row: physicalLine,
            message:
                'Linha com ${cells.length} colunas; esperadas $expectedWidth.',
          ),
        );
      }
      rows.add(RawImportRow(rowNumber: physicalLine, cells: cells));
    }

    if (rows.isEmpty) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'no_data_rows',
          message: 'Não havia linhas de dados para importar.',
        ),
      );
    }
    if (decimalSeparator.isEmpty || decimalSeparator.length > 1) {
      issues.add(
        const ImportIssue(
          level: ImportIssueLevel.error,
          code: 'decimal_separator',
          message: 'Escolha um separador decimal válido.',
        ),
      );
    }

    return ParsedImportFile(
      headers: List<String>.unmodifiable(headers),
      rows: List<RawImportRow>.unmodifiable(rows),
      issues: List<ImportIssue>.unmodifiable(issues),
    );
  }

  /// Mapeia cabeçalhos reconhecidos para colunas lógicas.
  static Map<ImportField, int> suggestMapping(List<String> headers) {
    final Map<ImportField, int> mapping = <ImportField, int>{};
    for (int index = 0; index < headers.length; index++) {
      final String normalized = _normalize(headers[index]);
      if (normalized.isEmpty) continue;
      for (final MapEntry<ImportField, List<String>> entry in aliases.entries) {
        if (mapping.containsKey(entry.key)) continue;
        final bool matched = entry.value.any(
          (String alias) => normalized == _normalize(alias),
        );
        if (matched) mapping[entry.key] = index;
      }
    }
    return mapping;
  }

  /// Conversão numérica controlada. Nunca assume milhares de forma silenciosa:
  /// padrões ambíguos geram [NumericParse.ambiguous] para sinalização na UI.
  static NumericParse parseNumber(String raw, String decimalSeparator) {
    String text = raw.trim();
    if (text.isEmpty) return const NumericParse();
    text = text
        .replaceAll(RegExp(r'\s'), '')
        .replaceAll('\u00A0', '')
        .replaceAll('−', '-');
    if (decimalSeparator == ',' && text.contains('e')) {
      text = text.replaceAll(',', '.');
    }

    final bool hasComma = text.contains(',');
    final bool hasDot = text.contains('.');
    final String other = decimalSeparator == ',' ? '.' : ',';
    bool ambiguous = false;

    if (hasComma && hasDot) {
      final int lastComma = text.lastIndexOf(',');
      final int lastDot = text.lastIndexOf('.');
      final bool otherIsThousands = decimalSeparator == ','
          ? lastDot < lastComma
          : lastComma < lastDot;
      if (!otherIsThousands) {
        ambiguous = true;
        if (decimalSeparator == ',') {
          text = text.replaceAll('.', '');
        } else {
          text = text.replaceAll(',', '');
        }
      } else {
        text = text.replaceAll(other, '');
      }
      text = text.replaceAll(decimalSeparator, '.');
    } else if (text.contains(other)) {
      final bool looksLikeThousands = RegExp(
        r'^[+-]?\d{1,3}' + RegExp.escape(other) + r'(\d{3})+$',
      ).hasMatch(text);
      if (looksLikeThousands) {
        // Padrão típico de milhar (1.234), mas ainda sinalizado: sem
        // confirmação explícita isso também poderia ser um decimal.
        ambiguous = true;
        text = text.replaceAll(other, '');
      } else {
        ambiguous = true;
        text = text.replaceAll(other, '.');
      }
    } else if (decimalSeparator == ',') {
      text = text.replaceAll(',', '.');
    }

    final double? value = double.tryParse(text);
    if (value == null) {
      return NumericParse(ambiguous: ambiguous, errorCode: 'invalid_number');
    }
    return NumericParse(value: value, ambiguous: ambiguous);
  }

  List<List<String>> _rawRows(String content, String delimiter) {
    final List<List<String>> result = <List<String>>[];
    for (final String line in const LineSplitter().convert(content)) {
      if (line.trim().isEmpty) continue;
      final List<String> cells = _splitLine(line, delimiter);
      if (cells.isNotEmpty) result.add(cells);
    }
    return result;
  }

  List<String> _splitLine(String line, String delimiter) {
    final List<String> cells = <String>[];
    final StringBuffer buffer = StringBuffer();
    bool quoted = false;
    for (int i = 0; i < line.length; i++) {
      final String char = line[i];
      if (char == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
        continue;
      }
      if (!quoted && line.startsWith(delimiter, i)) {
        cells.add(buffer.toString().trim());
        buffer.clear();
        i += delimiter.length - 1;
        continue;
      }
      buffer.write(char);
    }
    cells.add(buffer.toString().trim());
    return cells;
  }

  int _countOutsideQuotes(String line, String delimiter) {
    int count = 0;
    bool quoted = false;
    for (int i = 0; i < line.length; i++) {
      final String char = line[i];
      if (char == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          i++;
        } else {
          quoted = !quoted;
        }
        continue;
      }
      if (!quoted && line.startsWith(delimiter, i)) {
        count++;
        i += delimiter.length - 1;
      }
    }
    return count;
  }

  bool _looksLikeHeader(List<List<String>> rows) {
    if (rows.isEmpty) return true;
    final List<String> first = rows.first;
    int recognized = 0;
    for (final String cell in first) {
      final String normalized = _normalize(cell);
      if (normalized.isEmpty) continue;
      final bool isAlias = aliases.values
          .expand((List<String> values) => values)
          .map(_normalize)
          .any((String alias) => alias == normalized);
      if (isAlias) recognized++;
    }
    if (recognized > 0) return true;

    final List<String> rest = rows
        .skip(1)
        .expand((List<String> row) => row)
        .toList();
    final bool firstIsNumeric = first.any(
      (String cell) => parseNumber(cell, '.').value != null,
    );
    final bool restIsNumeric =
        rest.isNotEmpty &&
        rest
            .take(10)
            .every((String cell) => parseNumber(cell, '.').value != null);
    return !firstIsNumeric || (restIsNumeric && !firstIsNumeric);
  }

  String _detectDecimalSeparator(List<List<String>> rows) {
    int commas = 0;
    int dots = 0;
    for (final List<String> row in rows) {
      for (final String cell in row) {
        final bool numericish = RegExp(r'^\s*[+-]?[\d.,]+').hasMatch(cell);
        if (!numericish) continue;
        commas += ','.allMatches(cell).length;
        dots += '.'.allMatches(cell).length;
      }
    }
    if (commas == dots) return '.';
    return commas > dots ? ',' : '.';
  }

  ({String content, String encoding}) _decodeAuto(Uint8List bytes) {
    if (bytes.isEmpty) return (content: '', encoding: 'utf8');
    final Uint8List payload = _hasUtf8Bom(bytes) ? bytes.sublist(3) : bytes;
    try {
      return (content: utf8.decode(payload), encoding: 'utf8');
    } on FormatException {
      return (content: latin1.decode(payload), encoding: 'latin1');
    }
  }

  bool _hasUtf8Bom(Uint8List bytes) =>
      bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF;

  String _stripBom(String value) =>
      value.startsWith('\uFEFF') ? value.substring(1) : value;

  bool _hasSepDirective(String content) =>
      _sepDirective(_stripBom(content)).isNotEmpty;

  String _sepDirective(String content) {
    final String firstLine =
        const LineSplitter().convert(content).firstOrNull?.trim() ?? '';
    final RegExp pattern = RegExp(r'^sep\s*=\s*(.)$', caseSensitive: false);
    final RegExpMatch? match = pattern.firstMatch(firstLine);
    if (match == null) return '';
    final String delimiter = match.group(1)!;
    return candidateDelimiters.contains(delimiter) ? delimiter : '';
  }

  String _removeSepDirective(String content) {
    final String firstLine =
        const LineSplitter().convert(content).firstOrNull?.trim() ?? '';
    if (_sepDirective(content).isEmpty ||
        !firstLine.toLowerCase().startsWith('sep=')) {
      return content;
    }
    final int newline = content.indexOf('\n');
    return newline < 0 ? '' : content.substring(newline + 1);
  }

  static String _normalize(String value) {
    String result = value.trim().toLowerCase();
    const Map<String, String> accents = <String, String>{
      'á': 'a',
      'à': 'a',
      'ã': 'a',
      'â': 'a',
      'é': 'e',
      'ê': 'e',
      'í': 'i',
      'ó': 'o',
      'ô': 'o',
      'õ': 'o',
      'ú': 'u',
      'ç': 'c',
    };
    accents.forEach((String key, String replacement) {
      result = result.replaceAll(key, replacement);
    });
    return result.replaceAll(RegExp(r'[\s_\-]+'), '');
  }
}
