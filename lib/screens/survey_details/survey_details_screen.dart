import 'dart:io';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/point.dart';
import '../../models/survey.dart';
import '../../services/export_service.dart';
import '../../services/geo_calculation_service.dart';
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

/// Tela "Detalhes do levantamento" do print 7, agora com nome, data e pontos
/// vindos do Drift. Mapa e exportação seguem sem implementação.
class SurveyDetailsScreen extends StatefulWidget {
  const SurveyDetailsScreen({super.key, this.surveyId, this.surveyName});

  /// Id do levantamento usado para buscar os dados locais.
  final String? surveyId;

  /// Nome opcional recebido pela lista para exibição imediata. O nome gravado
  /// no Drift tem precedência quando disponível.
  final String? surveyName;

  @override
  State<SurveyDetailsScreen> createState() => _SurveyDetailsScreenState();
}

class _SurveyDetailsScreenState extends State<SurveyDetailsScreen> {
  final SurveyRepository _surveyRepository = SurveyRepository(appDatabase);
  final PointRepository _pointRepository = PointRepository(appDatabase);
  final ExportService _exportService = ExportService();

  Survey? _survey;
  List<SurveyPoint> _points = const <SurveyPoint>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSurvey();
  }

  Future<void> _loadSurvey() async {
    final String? id = widget.surveyId;
    if (id == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final Survey? survey = await _surveyRepository.getSurveyById(id);
    final List<SurveyPoint> points =
        await _pointRepository.watchPointsBySurvey(id).first;
    if (!mounted) return;
    setState(() {
      _survey = survey;
      _points = points;
      _isLoading = false;
    });
  }

  String get _surveyName =>
      _survey?.name ??
      widget.surveyName ??
      'Levantamento não identificado';

  String get _pointsLabel {
    final int count = _points.length;
    return count == 1 ? '1 ponto coletado' : '$count pontos coletados';
  }

  /// Rótulo em pt-BR para o status gravado no Drift.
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

  /// Pontos na ordem em que foram capturados, já no formato exigido por
  /// latlong2 (latitude, longitude).
  List<LatLng> get _latLngs => _points
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList(growable: false);

  // Formatação manual em pt-BR, sem adicionar dependência de intl.
  String _formatNumber(double value, [int digits = 1]) =>
      value.toStringAsFixed(digits).replaceAll('.', ',');

  /// Exporta o levantamento aberto para CSV no dispositivo.
  Future<void> _exportCsv() async {
    final String? surveyId = widget.surveyId;
    if (surveyId == null) {
      _showMessage('Nenhum levantamento selecionado para exportar.');
      return;
    }
    try {
      final File file = await _exportService.exportSurvey(surveyId);
      _showMessage('CSV salvo em ${file.path.split(RegExp(r'[\\/]')).last}.');
    } catch (_) {
      _showMessage('Não foi possível exportar o CSV. Tente novamente.');
    }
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
    final MeasurementResult measurement = measurePolygon(_latLngs);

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
                        areaLabel: '${_formatNumber(measurement.areaSquareMeters)} m²',
                        areaHectaresLabel:
                            '${_formatNumber(measurement.areaHectares, 3)} ha',
                        perimeterLabel:
                            '${_formatNumber(measurement.perimeterMeters)} m',
                      ),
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
                        for (int index = 0; index < _points.length; index++) ...[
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
              onPhotosTap: () => _openPhotos(context),
              onNotesTap: () => _openNotes(context),
              onExportTap: _exportCsv,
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
    required this.onPhotosTap,
    required this.onNotesTap,
    required this.onExportTap,
  });

  final VoidCallback onMapTap;
  final VoidCallback onPhotosTap;
  final VoidCallback onNotesTap;
  final VoidCallback onExportTap;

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
              const SizedBox(width: 12),
              Expanded(
                child: _DetailButton(
                  label: 'Exportar CSV',
                  icon: Icons.download,
                  onPressed: onExportTap,
                ),
              ),
            ],
          ),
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
