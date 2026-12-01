import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/app_database.dart';
import '../data/repositories/import_batch_repository.dart';
import '../data/repositories/note_repository.dart';
import '../data/repositories/photo_repository.dart';
import '../data/repositories/point_repository.dart';
import '../data/repositories/survey_repository.dart';
import '../models/import_batch.dart';
import '../models/note.dart';
import '../models/photo.dart';
import '../models/point.dart';
import '../models/survey.dart';
import 'geo_calculation_service.dart';
import 'import/crs_catalog.dart';
import 'survey_measurement_service.dart';

/// Aviso obrigatório sobre precisão, incluído como coluna em todas as linhas.
const String kGpsAccuracyNotice =
    'Coordenadas de GPS de smartphone não são topograficamente precisas; '
    'a precisão depende do dispositivo, do ambiente e do sinal GNSS.';

const String kImportedCoordinateNotice =
    'Coordenadas importadas de equipamento profissional; a precisão informada, '
    'quando houver, é a declarada na origem e não foi criada pelo GeoField.';

/// Dados completos de um levantamento para exportação.
class SurveyExportData {
  const SurveyExportData({
    required this.survey,
    required this.points,
    required this.notes,
    required this.photos,
    this.batches = const <ImportBatch>[],
  });

  final Survey survey;
  final List<SurveyPoint> points;
  final List<Note> notes;
  final List<Photo> photos;
  final List<ImportBatch> batches;
}

/// Exportação CSV sem dependência de `csv`/`intl`.
///
/// O arquivo é gravado no diretório de documentos do app (`path_provider`),
/// em `geofield-exports`. Nada é enviado ao Supabase Storage.
class ExportService {
  ExportService({
    SurveyRepository? surveyRepository,
    PointRepository? pointRepository,
    NoteRepository? noteRepository,
    PhotoRepository? photoRepository,
    ImportBatchRepository? batchRepository,
  }) : _surveyRepository = surveyRepository ?? SurveyRepository(appDatabase),
       _pointRepository = pointRepository ?? PointRepository(appDatabase),
       _noteRepository = noteRepository ?? NoteRepository(appDatabase),
       _photoRepository = photoRepository ?? PhotoRepository(appDatabase),
       _batchRepository = batchRepository ?? ImportBatchRepository(appDatabase);

  final SurveyRepository _surveyRepository;
  final PointRepository _pointRepository;
  final NoteRepository _noteRepository;
  final PhotoRepository _photoRepository;
  final ImportBatchRepository _batchRepository;
  static const SurveyMeasurementService _measurement =
      SurveyMeasurementService();

  static const List<String> columns = <String>[
    'levantamento_id',
    'levantamento',
    'status',
    'criado_em',
    'ponto',
    'latitude',
    'longitude',
    'precisao_m',
    'origem',
    'capturado_em',
    'area_m2',
    'perimetro_m',
    'anotacoes',
    'fotos',
    'aviso_precisao_gps',
    // Colunas adicionadas pela importação profissional. As 15 anteriores
    // permanecem nas mesmas posições para não quebrar consumidores antigos.
    'sequencia',
    'codigo_ponto',
    'descricao',
    'elevacao_m',
    'x_original',
    'y_original',
    'crs_origem',
    'unidade_origem',
    'ordem_coordenadas',
    'precisao_equipamento',
    'lote_importacao_id',
    'arquivo_origem',
    'linha_origem',
    'metodo_area',
    'parametros_crs',
    'aviso_origem_coordenadas',
  ];

  /// Escapa uma célula conforme RFC 4180: aspas duplicadas e delimitadores
  /// entre aspas quando necessário.
  static String escapeCell(String value) {
    final bool needsQuotes =
        value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    final String escaped = value.replaceAll('"', '""');
    return needsQuotes ? '"$escaped"' : escaped;
  }

  /// Formata número com ponto decimal (padrão de interoperabilidade do CSV),
  /// independentemente do locale do dispositivo.
  static String number(double? value, [int digits = 6]) =>
      value == null ? '' : value.toStringAsFixed(digits);

  static String isoDate(DateTime value) => value.toUtc().toIso8601String();

  /// Gera o conteúdo CSV. Cada linha representa um ponto; levantamentos sem
  /// pontos ainda aparecem com uma linha de cabeçalho de dados vazia.
  String buildCsv(List<SurveyExportData> data) {
    final StringBuffer buffer = StringBuffer();
    // BOM UTF-8 para que o Excel em pt-BR reconheça acentos.
    buffer.write('\uFEFF');
    buffer.writeln(columns.map(escapeCell).join(','));

    for (final SurveyExportData item in data) {
      final MeasurementResult measurement = _measurement.measure(item.points);
      final String area = item.points.length < 3
          ? ''
          : number(measurement.areaSquareMeters, 2);
      final String perimeter = item.points.length < 2
          ? ''
          : number(measurement.perimeterMeters, 2);
      final String notes = item.notes
          .map((note) => '${note.title}: ${note.body}')
          .join(' | ');
      final String photos = item.photos
          .map((photo) => photo.imagePath.split(RegExp(r'[\\/]')).last)
          .join(' | ');

      final List<String> base = <String>[
        item.survey.id,
        item.survey.name,
        item.survey.status,
        isoDate(item.survey.createdAt),
      ];
      final List<String> common = <String>[area, perimeter, notes, photos];
      final Map<String, ImportBatch> batchesById = <String, ImportBatch>{
        for (final ImportBatch batch in item.batches) batch.id: batch,
      };
      final String method = measurement.method.label;

      if (item.points.isEmpty) {
        buffer.writeln(
          <String>[
            ...base,
            '',
            '',
            '',
            '',
            '',
            '',
            ...common,
            '',
            ..._emptyMetadata(method),
          ].map(escapeCell).join(','),
        );
        continue;
      }

      for (int index = 0; index < item.points.length; index++) {
        final SurveyPoint point = item.points[index];
        final bool imported = point.source == PointSource.imported;
        final List<String> row = <String>[
          ...base,
          'P${(index + 1).toString().padLeft(2, '0')}',
          number(point.latitude),
          number(point.longitude),
          number(point.accuracy, 2),
          point.source,
          isoDate(point.capturedAt),
          ...common,
          // O aviso de GPS não se aplica a coordenadas vindas de arquivo.
          imported ? '' : kGpsAccuracyNotice,
          ..._metadataFor(point, batchesById[point.importBatchId], method),
        ];
        buffer.writeln(row.map(escapeCell).join(','));
      }
    }
    return buffer.toString();
  }

  List<String> _metadataFor(
    SurveyPoint point,
    ImportBatch? batch,
    String method,
  ) {
    final bool imported = point.source == PointSource.imported;
    final String? crs = point.sourceCrs;
    return <String>[
      imported ? point.sequence.toString() : '',
      point.pointCode ?? '',
      point.description ?? '',
      number(point.elevation, 3),
      number(point.originalEasting, 6),
      number(point.originalNorthing, 6),
      crs ?? '',
      imported ? (point.sourceUnit ?? '') : '',
      imported ? _coordinateOrder(batch) : '',
      number(point.equipmentAccuracy, 3),
      point.importBatchId ?? '',
      batch?.fileName ?? '',
      point.sourceRow?.toString() ?? '',
      method,
      imported ? (CrsCatalog.find(crs ?? '')?.definition ?? '') : '',
      imported ? kImportedCoordinateNotice : '',
    ];
  }

  List<String> _emptyMetadata(String method) => <String>[
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    '',
    method,
    '',
    '',
  ];

  String _coordinateOrder(ImportBatch? batch) {
    if (batch == null) return '';
    try {
      final Map<String, dynamic> settings =
          jsonDecode(batch.settingsJson) as Map<String, dynamic>;
      return (settings['coordinate_order'] as String?) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Carrega todos os dados locais de um levantamento e monta as linhas.
  Future<SurveyExportData> loadSurvey(String surveyId) async {
    final Survey? survey = await _surveyRepository.getSurveyById(surveyId);
    if (survey == null) {
      throw StateError('Levantamento $surveyId não encontrado.');
    }
    return _loadData(survey);
  }

  Future<SurveyExportData> _loadData(Survey survey) async {
    final List<SurveyPoint> points = await _pointRepository
        .watchPointsBySurvey(survey.id)
        .first;
    final List<Note> notes = await _noteRepository
        .watchNotesBySurvey(survey.id)
        .first;
    final List<Photo> photos = await _photoRepository
        .watchPhotosBySurvey(survey.id)
        .first;
    final List<ImportBatch> batches = await _batchRepository.batchesBySurvey(
      survey.id,
    );
    return SurveyExportData(
      survey: survey,
      points: points,
      notes: notes,
      photos: photos,
      batches: batches,
    );
  }

  /// Grava o CSV no diretório de documentos do app e retorna o arquivo.
  Future<File> writeCsv({
    required String content,
    String fileName = 'geofield.csv',
  }) async {
    final Directory documents = await getApplicationDocumentsDirectory();
    final Directory target = Directory(
      '${documents.path}${Platform.pathSeparator}geofield-exports',
    );
    await target.create(recursive: true);
    final File file = File('${target.path}${Platform.pathSeparator}$fileName');
    return file.writeAsString(content, flush: true);
  }

  /// Atalho usado pelos botões de exportação: monta e grava o CSV.
  Future<File> exportSurvey(String surveyId) async {
    final String csv = buildCsv(<SurveyExportData>[await loadSurvey(surveyId)]);
    final String safeName = _safeFileName(surveyId);
    return writeCsv(content: csv, fileName: 'levantamento-$safeName.csv');
  }

  String _safeFileName(String id) =>
      id.replaceAll(RegExp(r'[^a-zA-Z0-9-_]'), '_');
}
