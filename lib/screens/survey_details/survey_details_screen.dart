import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/point.dart';
import '../../models/survey.dart';
import '../../models/import/import_preview.dart';
import '../../services/csv_share_service.dart';
import '../../services/export_service.dart';
import '../../services/geo_calculation_service.dart';
import '../../services/survey_measurement_service.dart';
import '../import/import_coordinates_screen.dart';
import '../notes/notes_screen.dart';
import '../photo/photo_screen.dart';
import '../survey_map_view/survey_map_view_screen.dart';

// Tokens de DESIGN.md; valores que só existem no print 7 estão marcados
// no ponto de uso.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorSurface = Color(0xFFFFFFFF);
const Color _colorBorder = Color(0xFFE2E7E2);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorOnPrimary = Color(0xFFFFFFFF);

/// Tela "Detalhes do levantamento" do print 7, com nome, data e pontos vindos
/// do Drift. O mapa é somente de leitura e a exportação abre a folha nativa de
/// compartilhamento do dispositivo.
class SurveyDetailsScreen extends StatefulWidget {
  const SurveyDetailsScreen({
    super.key,
    this.surveyId,
    this.surveyName,
    this.surveyRepository,
    this.pointRepository,
    this.exportService,
    this.csvShareService,
  });

  /// Id do levantamento usado para buscar os dados locais.
  final String? surveyId;

  /// Nome opcional recebido pela lista para exibição imediata. O nome gravado
  /// no Drift tem precedência quando disponível.
  final String? surveyName;

  /// Repositório injetável para testes. Na aplicação, usa o banco local.
  final SurveyRepository? surveyRepository;

  /// Repositório de pontos injetável para testes.
  final PointRepository? pointRepository;

  /// Serviço de exportação injetável para testes. A exportação só é oferecida
  /// nos detalhes de um levantamento finalizado.
  final ExportService? exportService;

  /// Serviço de compartilhamento injetável para testes.
  final CsvShareService? csvShareService;

  @override
  State<SurveyDetailsScreen> createState() => _SurveyDetailsScreenState();
}

class _SurveyDetailsScreenState extends State<SurveyDetailsScreen> {
  late final SurveyRepository _surveyRepository;
  late final PointRepository _pointRepository;
  late final ExportService _exportService;
  late final CsvShareService _csvShareService;
  final SurveyMeasurementService _measurementService =
      const SurveyMeasurementService();

  Survey? _survey;
  List<SurveyPoint> _points = const <SurveyPoint>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _surveyRepository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    _pointRepository = widget.pointRepository ?? PointRepository(appDatabase);
    _exportService = widget.exportService ?? ExportService();
    _csvShareService =
        widget.csvShareService ?? const SharePlusCsvShareService();
    _loadSurvey();
  }

  Future<void> _loadSurvey() async {
    final String? id = widget.surveyId;
    if (id == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final Survey? survey = await _surveyRepository.getSurveyById(id);
    final List<SurveyPoint> points = await _pointRepository
        .watchPointsBySurvey(id)
        .first;
    if (!mounted) return;
    setState(() {
      _survey = survey;
      _points = points;
      _isLoading = false;
    });
  }

  String get _surveyName =>
      _survey?.name ?? widget.surveyName ?? 'Levantamento não identificado';

  String get _pointsLabel {
    final int count = _points.length;
    return count == 1 ? '1 ponto coletado' : '$count pontos coletados';
  }

  String get _statusLabel =>
      _survey?.status == SurveyStatus.finished ? 'Finalizado' : 'Em andamento';

  /// Formatação manual para não adicionar dependências. Padrão dd/MM/yyyy
  /// definido na descrição da tela.
  String _formatDate(DateTime date) {
    final DateTime local = date.toLocal();
    final String day = local.day.toString().padLeft(2, '0');
    final String month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }

  String _formatNumber(double value, [int digits = 1]) =>
      value.toStringAsFixed(digits).replaceAll('.', ',');

  /// Exporta o levantamento aberto e abre a folha nativa de compartilhamento.
  ///
  /// O arquivo continua salvo em `geofield-exports`; o compartilhamento é uma
  /// etapa adicional para escolher WhatsApp, Gmail, Drive etc.
  Future<void> _exportCsv(ui.Rect? sharePositionOrigin) async {
    final String? surveyId = widget.surveyId;
    if (surveyId == null) {
      _showMessage('Nenhum levantamento selecionado para exportar.');
      return;
    }
    try {
      final File file = await _exportService.exportSurvey(surveyId);
      final CsvShareOutcome outcome = await _csvShareService.shareCsv(
        file,
        subject: 'GeoField - $_surveyName',
        sharePositionOrigin: sharePositionOrigin,
      );
      if (!mounted) return;
      final String fileName = _fileName(file);
      switch (outcome) {
        case CsvShareOutcome.shared:
          _showMessage('CSV pronto para compartilhar.');
        case CsvShareOutcome.dismissed:
          _showMessage('Compartilhamento cancelado. CSV salvo em $fileName.');
        case CsvShareOutcome.unavailable:
          _showMessage(
            'Compartilhamento indisponível neste dispositivo. '
            'CSV salvo em $fileName.',
          );
      }
    } catch (_) {
      _showMessage('Não foi possível compartilhar o CSV. Tente novamente.');
    }
  }

  String _fileName(File file) => file.path.split(RegExp(r'[\\/]')).last;

  /// Confirma e registra a finalização do levantamento aberto.
  ///
  /// A ação vivia na tela de medição; com a saída dessa tela, os detalhes
  /// passam a ser o único lugar onde o status é alterado.
  Future<void> _confirmFinalize() async {
    final String? surveyId = widget.surveyId;
    if (surveyId == null) {
      _showMessage('Nenhum levantamento selecionado para finalizar.');
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: _colorSurface,
          title: const Text(
            'Finalizar levantamento?',
            style: TextStyle(
              color: _colorText,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: const Text(
            'Deseja finalizar este levantamento? Ele será marcado como '
            'finalizado e não aparecerá mais como "em andamento".',
            style: TextStyle(
              color: _colorSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 20 / 14,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Finalizar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    await _surveyRepository.finalizeSurvey(surveyId);
    await _loadSurvey();
    if (!mounted) return;
    _showMessage('Levantamento finalizado com sucesso.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: _colorOnPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            height: 20 / 14,
          ),
        ),
        backgroundColor: _colorText,
      ),
    );
  }

  void _openNotes(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotesScreen(surveyId: widget.surveyId),
      ),
    );
  }

  void _openPhotos(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoScreen(surveyId: widget.surveyId),
      ),
    );
  }

  /// Abre o fluxo guiado de importação e recarrega os pontos ao concluir.
  Future<void> _openImport(BuildContext context) async {
    final String? id = widget.surveyId;
    if (id == null) {
      _showMessage(
        'Nenhum levantamento selecionado para importar coordenadas.',
      );
      return;
    }
    final ImportResult? result = await Navigator.of(context)
        .push<ImportResult?>(
          MaterialPageRoute<ImportResult?>(
            builder: (_) =>
                ImportCoordinatesScreen(surveyId: id, surveyName: _surveyName),
          ),
        );
    if (result != null && mounted) await _loadSurvey();
  }

  /// Abre o mapa somente de leitura com os pontos deste levantamento.
  void _openMapView(BuildContext context) {
    final String? id = widget.surveyId;
    if (id == null) {
      _showMessage('Nenhum levantamento selecionado para ver no mapa.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SurveyMapViewScreen(
          surveyId: id,
          surveyName: _surveyName,
          surveyRepository: _surveyRepository,
          pointRepository: _pointRepository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MeasurementResult measurement = _measurementService.measure(_points);

    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                // 16 px de margem lateral vem do print 7.
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    _DetailsHeader(statusLabel: _statusLabel),
                    const SizedBox(height: 24),
                    if (_isLoading)
                      // Texto estático: um indicador circular animado dentro
                      // da pilha de telas impediria pumpAndSettle nos testes.
                      const Center(
                        child: Text(
                          'Carregando levantamento...',
                          style: TextStyle(
                            color: _colorSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            height: 20 / 14,
                          ),
                        ),
                      )
                    else ...[
                      _SurveySummaryCard(
                        name: _surveyName,
                        statusLabel: _statusLabel,
                        dateLabel: _survey == null
                            ? 'Data não informada'
                            : _formatDate(_survey!.createdAt),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        _pointsLabel,
                        style: const TextStyle(
                          color: _colorText,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _MeasurementCard(
                        areaLabel:
                            '${_formatNumber(measurement.areaSquareMeters)} m²',
                        areaHectaresLabel:
                            '${_formatNumber(measurement.areaHectares, 3)} ha',
                        perimeterLabel:
                            '${_formatNumber(measurement.perimeterMeters)} m',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Método: ${measurement.method.label}',
                        style: const TextStyle(
                          color: _colorSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      for (final MeasurementIssue issue
                          in measurement.issues) ...[
                        const SizedBox(height: 4),
                        Text(
                          issue.message,
                          style: const TextStyle(
                            color: _colorSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      const Text(
                        'Pontos registrados',
                        style: TextStyle(
                          color: _colorText,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_points.isEmpty)
                        const _EmptyPoints()
                      else
                        for (
                          int index = 0;
                          index < _points.length;
                          index++
                        ) ...[
                          _PointCard(index: index, point: _points[index]),
                          const SizedBox(height: 12),
                        ],
                    ],
                  ],
                ),
              ),
            ),
            // Não há botão "Finalizar" neste rodapé. Quando existir, ele deve
            // ser ocultado ou desabilitado quando _survey?.status for finished.
            _DetailsFooter(
              onMapTap: () => _openMapView(context),
              onImportTap: () => _openImport(context),
              onPhotosTap: () => _openPhotos(context),
              onNotesTap: () => _openNotes(context),
              onExportTap: _exportCsv,
              onFinalizeTap: _confirmFinalize,
              showExport: _survey?.status == SurveyStatus.finished,
              showFinalize: _survey?.status == SurveyStatus.inProgress,
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailsHeader extends StatelessWidget {
  const _DetailsHeader({required this.statusLabel});

  final String statusLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_left, color: _colorText, size: 24),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Detalhes do levantamento',
                style: TextStyle(
                  color: _colorText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 4),
              Text(
                statusLabel,
                style: TextStyle(
                  color: _colorSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SurveySummaryCard extends StatelessWidget {
  const _SurveySummaryCard({
    required this.name,
    required this.statusLabel,
    required this.dateLabel,
  });

  final String name;
  final String statusLabel;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                // Rótulos definidos na decisão do usuário; não vieram do Figma.
                Text(
                  statusLabel,
                  style: const TextStyle(
                    color: _colorPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      color: _colorPrimary,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        // O modelo Survey não possui localização. Texto neutro
                        // definido na descrição para manter a linha do print.
                        'Localização não informada',
                        // 13 px vem do print; DESIGN.md não traz 13 px regular.
                        style: TextStyle(
                          color: _colorSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: _colorPrimary,
                size: 20,
              ),
              const SizedBox(height: 4),
              Text(
                dateLabel,
                style: const TextStyle(
                  color: _colorSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MeasurementCard extends StatelessWidget {
  const _MeasurementCard({
    required this.areaLabel,
    required this.areaHectaresLabel,
    required this.perimeterLabel,
  });

  final String areaLabel;
  final String areaHectaresLabel;
  final String perimeterLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Área calculada',
                  style: TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  areaLabel,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  areaHectaresLabel,
                  style: const TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          Container(width: 1, height: 40, color: _colorBorder),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Perímetro calculado',
                  style: TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  perimeterLabel,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPoints extends StatelessWidget {
  const _EmptyPoints();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: const Text(
        'Nenhum ponto registrado neste levantamento.',
        style: TextStyle(
          color: _colorSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w400,
          height: 20 / 13,
        ),
      ),
    );
  }
}

class _PointCard extends StatelessWidget {
  const _PointCard({required this.index, required this.point});

  final int index;
  final SurveyPoint point;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: Row(
        children: [
          const Icon(Icons.location_on, color: _colorPrimary, size: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'P${(index + 1).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lat ${point.latitude.toStringAsFixed(6)} • '
                  'Lon ${point.longitude.toStringAsFixed(6)}',
                  style: const TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.check_circle_outline,
            color: _colorPrimary,
            size: 20,
          ),
        ],
      ),
    );
  }
}

class _DetailsFooter extends StatelessWidget {
  const _DetailsFooter({
    required this.onMapTap,
    required this.onImportTap,
    required this.onPhotosTap,
    required this.onNotesTap,
    required this.onExportTap,
    required this.onFinalizeTap,
    required this.showExport,
    required this.showFinalize,
  });

  final VoidCallback onMapTap;
  final VoidCallback onImportTap;
  final VoidCallback onPhotosTap;
  final VoidCallback onNotesTap;
  final Future<void> Function(ui.Rect? origin) onExportTap;
  final VoidCallback onFinalizeTap;
  final bool showExport;
  final bool showFinalize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(color: _colorBackground),
      child: Column(
        children: [
          // Hover/focus não definidos no Figma. Com onPressed sempre válido,
          // não há estado disabled; se houvesse, seria a opacidade do Material 3.
          _DetailButton(
            label: 'Ver pontos no mapa',
            icon: Icons.map,
            filled: true,
            onPressed: onMapTap,
          ),
          const SizedBox(height: 12),
          _DetailButton(
            label: 'Importar coordenadas',
            icon: Icons.upload_file,
            onPressed: onImportTap,
          ),
          const SizedBox(height: 12),
          _DetailButton(
            label: 'Ver imagens registradas',
            icon: Icons.photo_library,
            onPressed: onPhotosTap,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _DetailButton(
                  label: 'Consultar anotações',
                  icon: Icons.description,
                  onPressed: onNotesTap,
                ),
              ),
              // Exportar CSV só existe aqui, e apenas para levantamento
              // finalizado: o arquivo gerado é o deste surveyId.
              if (showExport) ...[
                const SizedBox(width: 12),
                Expanded(
                  // A origem do popover é necessária no iPad (share_plus).
                  child: Builder(
                    builder: (BuildContext context) {
                      return _DetailButton(
                        label: 'Exportar CSV',
                        icon: Icons.download,
                        onPressed: () {
                          final RenderBox? box =
                              context.findRenderObject() as RenderBox?;
                          onExportTap(
                            box == null
                                ? null
                                : box.localToGlobal(ui.Offset.zero) & box.size,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          // Finalizar existia apenas na tela de medição. Fora dela, o botão
          // aparece somente enquanto o levantamento está em andamento.
          if (showFinalize) ...[
            const SizedBox(height: 12),
            _DetailButton(
              label: 'Finalizar levantamento',
              icon: Icons.check_circle_outline,
              filled: true,
              onPressed: onFinalizeTap,
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailButton extends StatelessWidget {
  const _DetailButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final TextStyle textStyle = TextStyle(
      color: filled ? _colorOnPrimary : _colorPrimary,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    return SizedBox(
      height: filled ? 56 : 48,
      child: filled
          ? FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: 18),
              label: Text(label, style: textStyle),
              style: FilledButton.styleFrom(
                backgroundColor: _colorPrimary,
                foregroundColor: _colorOnPrimary,
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
            )
          : OutlinedButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: 18),
              label: Text(label, style: textStyle),
              style: OutlinedButton.styleFrom(
                backgroundColor: _colorBackground,
                foregroundColor: _colorPrimary,
                side: const BorderSide(color: _colorBorder, width: 1),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
    );
  }
}
