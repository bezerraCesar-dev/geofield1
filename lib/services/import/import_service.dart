import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../data/repositories/import_batch_repository.dart';
import '../../data/sync_service.dart';
import '../../models/import/import_issue.dart';
import '../../models/import/import_preview.dart';
import '../../models/import/import_settings.dart';
import '../../models/import_batch.dart';
import '../../models/point.dart';
import '../../services/auth_service.dart';
import 'coordinate_file_parser.dart';
import 'import_file_service.dart';
import 'import_validator.dart';

/// Arquivo lido e interpretado, ainda sem gravação no banco.
class ImportAnalysis {
  const ImportAnalysis({
    required this.detection,
    required this.parsed,
    required this.preview,
    required this.bytes,
  });

  final ImportDetection detection;
  final ParsedImportFile parsed;
  final ImportPreview preview;
  final Uint8List bytes;
}

/// Orquestra leitura, validação e gravação aditiva de pontos importados.
class ImportService {
  ImportService({
    AppDatabase? database,
    AuthService? authService,
    ImportFileService? fileService,
    CoordinateFileParser? parser,
    ImportValidator? validator,
    ImportBatchRepository? batchRepository,
    SyncService? syncService,
    Uuid? uuid,
  }) : _db = database ?? appDatabase,
       _authService = authService ?? AuthService(),
       _fileService = fileService ?? ImportFileService(),
       _parser = parser ?? CoordinateFileParser(),
       _validator = validator ?? ImportValidator(),
       // Usa o mesmo banco injetado; o repositório padrão com appDatabase
       // gravaria no banco errado em testes e em qualquer uso isolado.
       _batchRepository =
           batchRepository ?? ImportBatchRepository(database ?? appDatabase),
       _syncService = syncService ?? SyncService.instance,
       _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final AuthService _authService;
  final ImportFileService _fileService;
  final CoordinateFileParser _parser;
  final ImportValidator _validator;
  final ImportBatchRepository _batchRepository;
  final SyncService? _syncService;
  final Uuid _uuid;

  /// Lê, detecta e interpreta sem gravar nada.
  Future<ImportAnalysis> analyze({
    required SelectedImportFile file,
    required ImportSettings settings,
  }) async {
    _fileService.validate(file);
    final Uint8List bytes = await _fileService.readBytes(file);
    final DecodedImportFile decoded = _parser.decodeAndDetect(
      bytes,
      requestedEncoding: settings.encoding,
    );
    final ImportDetection detection = decoded.detection;
    final ParsedImportFile parsed = _parser.parse(
      decoded.content,
      delimiter: settings.delimiter,
      hasHeader: settings.hasHeader,
      decimalSeparator: settings.decimalSeparator,
      encoding: settings.encoding,
    );
    final ImportPreview preview = _validator.validate(parsed, settings);
    return ImportAnalysis(
      detection: detection,
      parsed: parsed,
      preview: preview,
      bytes: bytes,
    );
  }

  /// Grava lote e pontos em uma única transação local.
  ///
  /// A importação é sempre aditiva: nenhum ponto existente é substituído,
  /// apagado ou reordenado. Nada é gravado antes da confirmação da UI.
  Future<ImportResult> commit({
    required String surveyId,
    required SelectedImportFile file,
    required ImportPreview preview,
  }) async {
    _fileService.validate(file);
    if (preview.hasBlockingGlobalIssue) {
      throw const ImportFileException(
        'Corrija os erros indicados antes de confirmar a importação.',
      );
    }
    final List<InterpretedImportPoint> points = preview.importableRows;
    if (points.isEmpty) {
      throw const ImportFileException(
        'Nenhuma linha válida para importar. Revise o arquivo.',
      );
    }

    final String batchId = _uuid.v4();
    final String relativePath = await _fileService.copyOriginal(
      batchId: batchId,
      file: file,
    );
    final DateTime now = DateTime.now().toUtc();
    final String settingsJson = _encodeSettings(preview.settings.toJson());

    final ImportBatch batch = ImportBatch(
      id: batchId,
      userId: _authService.currentUserId,
      surveyId: surveyId,
      fileName: file.name,
      fileExtension: file.extension,
      storedFilePath: relativePath,
      settingsJson: settingsJson,
      importedCount: points.length,
      skippedCount: preview.skippedCount,
      warningCount: preview.warningCount,
      createdAt: now,
      updatedAt: now,
      deleted: false,
    );

    final List<SurveyPoint> newPoints = <SurveyPoint>[];
    for (final InterpretedImportPoint row in points) {
      newPoints.add(
        SurveyPoint(
          id: _uuid.v4(),
          userId: _authService.currentUserId,
          surveyId: surveyId,
          latitude: row.latitude!,
          longitude: row.longitude!,
          accuracy: null,
          source: PointSource.imported,
          capturedAt: now,
          createdAt: now,
          updatedAt: now,
          deleted: false,
          sequence: row.effectiveSequence,
          pointCode: row.pointCode,
          pointId: row.pointId,
          description: row.description,
          elevation: row.elevation,
          originalLatitude: row.originalLatitude,
          originalLongitude: row.originalLongitude,
          originalEasting: row.originalEasting,
          originalNorthing: row.originalNorthing,
          sourceCrs: preview.settings.crsCode,
          sourceUnit: preview.settings.unit,
          equipmentAccuracy: row.equipmentAccuracy,
          equipmentQuality: row.equipmentQuality,
          importBatchId: batchId,
          sourceRow: row.sourceRow,
        ),
      );
    }

    await _db.transaction(() async {
      await _db.into(_db.importBatches).insert(batch.toCompanion());
      for (final SurveyPoint point in newPoints) {
        await _db.into(_db.points).insert(point.toCompanion());
      }
    });

    // Sync é best-effort: o uso offline nunca depende do Supabase.
    await _syncService?.pushBatch(batch);
    for (final SurveyPoint point in newPoints) {
      await _syncService?.pushPoint(point);
    }

    final List<ImportIssue> issues = <ImportIssue>[
      ...preview.globalIssues,
      for (final InterpretedImportPoint row in points) ...row.issues,
    ];

    return ImportResult(
      batchId: batchId,
      surveyId: surveyId,
      importedCount: points.length,
      skippedCount: preview.skippedCount,
      warningCount: preview.warningCount,
      issues: issues,
    );
  }

  Future<List<dynamic>> watchBatches(String surveyId) =>
      _batchRepository.batchesBySurvey(surveyId);

  String _encodeSettings(Map<String, dynamic> settings) => jsonEncode(settings);
}
