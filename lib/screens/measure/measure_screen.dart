import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/point.dart';
import '../../models/survey.dart';
import '../../services/current_position_service.dart';
import '../../services/gps_capture_service.dart';
import '../../services/geo_calculation_service.dart';
import '../notes/notes_screen.dart';
import '../photo/photo_screen.dart';
import '../survey_map_view/survey_map_view_screen.dart';

// Mantém o teste existente importando apenas measure_screen.dart.
export 'measure_calculations.dart';

// Tokens de DESIGN.md; valores que só existem no print 3 estão marcados
// no ponto de uso.
const Color _colorBackground = Color(0xFF234B3A);
const Color _colorSurface = Color(0xFFF7F7F2);
const Color _colorBorder = Color(0xFFE2E7E2);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorWarningBackground = Color(0xFFFFF2E0);
const Color _colorWarningIcon = Color(0xFFF48B39);

/// Mensagem exibida quando a tela é aberta sem um levantamento selecionado.
const String _kNoSurveyMessage =
    'Nenhum levantamento selecionado. Crie um levantamento primeiro.';

String _pointName(int index) =>
    'P${(index + 1).toString().padLeft(2, '0')}';

String _pointCoordinates(SurveyPoint point) =>
    '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';

String _pointSourceLabel(SurveyPoint point) {
  if (point.source != 'automatic') return 'Manual / mapa';
  final double? accuracy = point.accuracy;
  return accuracy == null ? 'GPS' : 'GPS • ± ${accuracy.toStringAsFixed(1)} m';
}

/// Entrada já validada do diálogo de coordenadas.
class _CoordinateInput {
  const _CoordinateInput(this.latitude, this.longitude);

  final double latitude;
  final double longitude;
}

/// Tela "Medir terreno" do print 3, com mapa real (`flutter_map`), captura
/// automática de GPS no botão principal e cálculos geodésicos com `latlong2`.
///
/// O botão "Coletar ponto" pede permissão ao celular, obtém a posição pelo
/// plugin de localização e grava o ponto. A entrada manual e o toque no mapa
/// continuam disponíveis como alternativa. Nenhum ponto é criado sem um
/// levantamento selecionado.
class MeasureScreen extends StatefulWidget {
  const MeasureScreen({
    super.key,
    this.initialSurveyId,
    this.surveyRepository,
    this.pointRepository,
    this.locationCapture,
    this.currentPositionService,
  });

  /// Quando informado, carrega este levantamento. Sem ele, a tela apenas avisa.
  final String? initialSurveyId;

  /// Repositório injetável para testes. Na aplicação, usa o banco local.
  final SurveyRepository? surveyRepository;

  /// Repositório de pontos injetável para testes.
  final PointRepository? pointRepository;

  /// Serviço de captura legado, mantido para compatibilidade dos testes.
  final LocationCapture? locationCapture;

  /// Leitura pontual da posição atual. Quando ausente, usa `geolocator`.
  final CurrentPositionService? currentPositionService;

  @override
  State<MeasureScreen> createState() => _MeasureScreenState();
}

class _MeasureScreenState extends State<MeasureScreen> {
  late final SurveyRepository _surveyRepository;
  late final PointRepository _pointRepository;
  late final CurrentPositionService _positionService;

  /// Controlador externo do mapa: só é movido depois de `onMapReady`.
  final MapController _mapController = MapController();

  Survey? _survey;
  String? _surveyId;
  List<SurveyPoint> _points = const <SurveyPoint>[];
  bool _isLocating = false;

  /// Modo de caminhamento: escuta a stream do geolocator e grava um ponto a
  /// cada deslocamento mínimo, sem exigir toques do usuário.
  StreamSubscription<Position>? _walkSubscription;
  bool _isWalking = false;
  int _walkPointCount = 0;
  bool _poorAccuracyWarned = false;

  /// Posição real lida por `geolocator` ao abrir a tela e no botão principal.
  Position? _currentPosition;

  /// Impede chamar o controller antes do `FlutterMap` existir ou depois do
  /// dispose — era a origem provável do assertion ao sair da tela.
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _surveyRepository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    _pointRepository = widget.pointRepository ?? PointRepository(appDatabase);
    _positionService = widget.currentPositionService ??
        (widget.locationCapture != null
            ? LegacyLocationCapturePositionService(widget.locationCapture!)
            : GeolocatorCurrentPositionService());
    if (widget.initialSurveyId == null) {
      // O ScaffoldMessenger só existe depois do primeiro frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showMessage(_kNoSurveyMessage);
      });
      return;
    }
    unawaited(_loadInitialSurvey());
    unawaited(_initializeLocation());
  }

  @override
  void dispose() {
    // Nenhum callback assíncrono poderá tocar o controller depois disso.
    _mapReady = false;
    // Cancela também a escuta contínua do caminhamento.
    unawaited(_walkSubscription?.cancel());
    _walkSubscription = null;
    // O FlutterMap não descarta controllers externos; fazemos aqui para não
    // deixar listeners/streams vazando.
    _mapController.dispose();
    super.dispose();
  }

  /// Chamado pelo `MapOptions.onMapReady`, já no frame em que o mapa existe.
  void _onMapReady() {
    if (!mounted) return;
    setState(() => _mapReady = true);
    _moveMapToCurrentPosition();
  }

  /// Move o mapa para a posição real somente quando é seguro fazê-lo.
  void _moveMapToCurrentPosition() {
    final Position? position = _currentPosition;
    if (!mounted || !_mapReady || position == null) return;
    _mapController.move(
      LatLng(position.latitude, position.longitude),
      16,
    );
  }

  List<LatLng> get _latLngs => _points
      .map(
        (point) => LatLng(point.latitude, point.longitude),
      )
      .toList(growable: false);

  MeasurementResult get _measurement => measurePolygon(_latLngs);

  /// Carrega apenas o levantamento informado pela tela chamadora.
  ///
  /// Não existe mais fallback para "o mais recente" nem criação automática:
  /// Medir terreno sempre trabalha sobre um levantamento já selecionado.
  Future<void> _loadInitialSurvey() async {
    final String? requestedId = widget.initialSurveyId;
    if (requestedId == null) return;

    final Survey? requested = await _surveyRepository.getSurveyById(requestedId);
    if (!mounted) return;
    if (requested == null) {
      _showMessage(_kNoSurveyMessage);
      return;
    }

    setState(() {
      _survey = requested;
      _surveyId = requested.id;
    });
    await _loadPoints(requested.id);
  }

  /// Recarrega a lista a partir do Drift para recalcular área e perímetro.
  Future<void> _loadPoints(String surveyId) async {
    final List<SurveyPoint> points =
        await _pointRepository.watchPointsBySurvey(surveyId).first;
    if (!mounted) return;
    setState(() => _points = points);
  }

  /// Lê a posição atual ao abrir a tela para centralizar o mapa e mostrar o
  /// marcador. Falha de permissão/GPS apenas avisa: a tela continua utilizável
  /// pelo mapa ou pela entrada manual.
  Future<void> _initializeLocation() async {
    final CurrentPositionResult result =
        await _positionService.readCurrentPosition();
    if (!mounted) return;

    final Position? position = result.position;
    if (position == null) {
      // Permissão negada ou GPS desligado: avisa, mas não trava a tela.
      _showCaptureMessage(result);
      return;
    }

    setState(() => _currentPosition = position);
    // Se o mapa já estiver pronto, centraliza agora; se não, o onMapReady
    // fará isso assim que o FlutterMap existir.
    _moveMapToCurrentPosition();
  }

  /// Exige um levantamento selecionado antes de qualquer ação que grave dados.
  String? _requireSurveyId() {
    final String? id = _surveyId;
    if (id == null) _showMessage(_kNoSurveyMessage);
    return id;
  }

  /// Ação principal: pede permissão, captura a posição pelo GPS e grava o ponto.
  /// Nunca abre o diálogo de digitação — esse caminho é explicitamente manual.
  Future<void> _collectGpsPoint() async {
    final String? surveyId = _requireSurveyId();
    if (surveyId == null || _isLocating) return;

    setState(() => _isLocating = true);
    late final CurrentPositionResult result;
    try {
      // O botão principal sempre pede uma posição nova: nunca reaproveita a
      // leitura usada para centralizar o mapa.
      result = await _positionService.readCurrentPosition();
    } catch (_) {
      result = CurrentPositionResult.failure(
        'Não foi possível capturar a localização. Tente novamente.',
      );
    }
    if (!mounted) return;
    setState(() => _isLocating = false);

    final Position? position = result.position;
    if (position == null) {
      _showCaptureMessage(result);
      return;
    }

    final double accuracy = position.accuracy;
    await _pointRepository.addPoint(
      surveyId: surveyId,
      lat: position.latitude,
      lng: position.longitude,
      accuracy: accuracy,
      source: 'automatic',
      capturedAt: position.timestamp.toUtc(),
    );
    await _loadPoints(surveyId);
    if (!mounted) return;
    setState(() => _currentPosition = position);
    _moveMapToCurrentPosition();

    final String precision = ' Precisão: ± ${accuracy.toStringAsFixed(1)} m.';
    final String qualityWarning = accuracy > 20
        ? ' Precisão baixa: confira o ponto antes de usar.'
        : '';
    _showMessage('Ponto capturado por GPS.$precision$qualityWarning');
  }

  /// Mensagem de falha da captura, com atalho para configurações quando a
  /// permissão foi negada permanentemente.
  void _showCaptureMessage(CurrentPositionResult result) {
    if (!mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.message ?? 'Não foi possível capturar a localização.',
          style: const TextStyle(
            color: _colorSurface,
            fontSize: 14,
            height: 20 / 14,
          ),
        ),
        backgroundColor: _colorText,
        action: result.canOpenSettings
            ? SnackBarAction(
                label: 'Abrir configurações',
                textColor: _colorWarningIcon,
                onPressed: () => _positionService.openSettings(),
              )
            : null,
      ),
    );
  }

  String _formatNumber(double value, [int digits = 1]) =>
      value.toStringAsFixed(digits).replaceAll('.', ',');

  /// Inicia a captura contínua: o geolocator entrega posições a cada 5 m e
  /// cada uma vira um ponto automático no Drift.
  Future<void> _startWalking() async {
    final String? surveyId = _requireSurveyId();
    if (surveyId == null || _isWalking) return;

    setState(() {
      _isWalking = true;
      _walkPointCount = 0;
      _poorAccuracyWarned = false;
    });

    try {
      final Stream<Position> stream = _positionService.getPositionStream();
      _walkSubscription = stream.listen(
        (Position position) =>
            unawaited(_onWalkingPosition(position, surveyId)),
        onError: (Object error) {
          if (!mounted) return;
          unawaited(_walkSubscription?.cancel());
          _walkSubscription = null;
          setState(() => _isWalking = false);
          _showMessage(
            'Não foi possível iniciar o caminhamento. '
            'Verifique a permissão de localização.',
          );
        },
        onDone: () {
          if (mounted && _isWalking) unawaited(_stopWalking());
        },
        cancelOnError: true,
      );
      _showMessage('Caminhamento iniciado. Caminhe ao redor do terreno.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _isWalking = false);
      _showMessage('Caminhamento indisponível neste dispositivo.');
    }
  }

  /// Grava uma posição recebida durante o caminhamento.
  ///
  /// Posições com erro estimado acima de 20 m são descartadas (aviso único)
  /// para não distorcer a área. A lista da tela é recarregada a cada ponto.
  Future<void> _onWalkingPosition(Position position, String surveyId) async {
    if (!mounted || !_isWalking) return;

    final double accuracy = position.accuracy;
    if (accuracy > 20) {
      if (!_poorAccuracyWarned) {
        _poorAccuracyWarned = true;
        _showMessage(
          'Precisão baixa (± ${accuracy.toStringAsFixed(1)} m). '
          'Pontos com erro acima de 20 m são descartados.',
        );
      }
      return;
    }

    try {
      await _pointRepository.addPoint(
        surveyId: surveyId,
        lat: position.latitude,
        lng: position.longitude,
        accuracy: accuracy,
        source: 'automatic',
        capturedAt: position.timestamp.toUtc(),
      );
      await _loadPoints(surveyId);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Não foi possível salvar um ponto do caminhamento.');
      return;
    }

    if (!mounted || !_isWalking) return;
    setState(() => _walkPointCount++);
  }

  /// Encerra a escuta, recarrega os pontos e mostra o resumo geodésico.
  Future<void> _stopWalking() async {
    if (!_isWalking) return;
    await _walkSubscription?.cancel();
    _walkSubscription = null;
    if (!mounted) return;
    setState(() => _isWalking = false);

    final String? surveyId = _surveyId;
    if (surveyId == null) return;
    await _loadPoints(surveyId);
    if (!mounted) return;

    // Área exige pelo menos três pontos; com menos, o caminhamento ainda é
    // encerrado, mas mostramos o aviso em vez de um número enganoso.
    if (_points.length < 3) {
      _showMessage(
        'Caminhamento encerrado. Foram registrados ${_points.length} '
        '${_points.length == 1 ? 'ponto' : 'pontos'}; '
        'são necessários pelo menos 3 para calcular a área.',
      );
      return;
    }
    _showWalkingSummary(measurePolygon(_latLngs));
  }

  void _showWalkingSummary(MeasurementResult result) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: _colorSurface,
        title: const Text(
          'Caminhamento concluído',
          style: TextStyle(
            color: _colorText,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'Pontos registrados: ${_points.length}\n'
          'Área: ${_formatNumber(result.areaSquareMeters)} m² '
          '(${_formatNumber(result.areaHectares, 3)} ha)\n'
          'Perímetro: ${_formatNumber(result.perimeterMeters)} m\n\n'
          'Atenção: coordenadas de GPS de smartphone não são topograficamente '
          'precisas; a precisão depende do dispositivo, do ambiente e do sinal '
          'GNSS.',
          style: const TextStyle(
            color: _colorText,
            fontSize: 14,
            height: 20 / 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  /// Abre o mesmo mapa somente de leitura usado nos detalhes, para surveys
  /// já finalizados.
  void _openMapView() {
    final String? id = _surveyId;
    if (id == null) {
      _showMessage('Nenhum levantamento selecionado para ver no mapa.');
      return;
    }
    Navigator.maybeOf(context)?.push(
      MaterialPageRoute<void>(
        builder: (_) => SurveyMapViewScreen(
          surveyId: id,
          surveyName: _survey?.name ?? 'Levantamento',
          surveyRepository: _surveyRepository,
          pointRepository: _pointRepository,
        ),
      ),
    );
  }

  /// Abre o diálogo de coordenadas. [initial] vem de um toque no mapa; sem
  /// valor inicial, os campos são pré-preenchidos com o último ponto (quando
  /// existir) ou ficam vazios. É um caminho manual, não o botão principal.
  Future<void> _openCoordinateDialog({LatLng? initial}) async {
    final String? surveyId = _requireSurveyId();
    if (surveyId == null) return;

    final SurveyPoint? last = _points.isEmpty ? null : _points.last;
    final String initialLat = initial?.latitude.toStringAsFixed(6) ??
        (last == null ? '' : last.latitude.toStringAsFixed(6));
    final String initialLng = initial?.longitude.toStringAsFixed(6) ??
        (last == null ? '' : last.longitude.toStringAsFixed(6));

    final TextEditingController latController =
        TextEditingController(text: initialLat);
    final TextEditingController lngController =
        TextEditingController(text: initialLng);

    final _CoordinateInput? input = await showDialog<_CoordinateInput>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: _colorSurface,
          title: const Text(
            'Adicionar ponto',
            style: TextStyle(
              color: _colorText,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Form(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: latController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  autofocus: initial == null,
                  decoration: const InputDecoration(labelText: 'Latitude'),
                  validator: (String? value) =>
                      _validateCoordinate(value, -90, 90, 'latitude'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: lngController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Longitude'),
                  validator: (String? value) =>
                      _validateCoordinate(value, -180, 180, 'longitude'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Coordenadas de GPS de smartphone não são topograficamente '
                  'precisas. A precisão depende do dispositivo, do ambiente e '
                  'do sinal GNSS.',
                  style: TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    height: 16 / 11,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final String latText = latController.text.trim();
                final String lngText = lngController.text.trim();
                final String? latError =
                    _validateCoordinate(latText, -90, 90, 'latitude');
                final String? lngError =
                    _validateCoordinate(lngText, -180, 180, 'longitude');
                if (latError != null || lngError != null) return;
                Navigator.of(context).pop(
                  _CoordinateInput(
                    double.parse(latText.replaceAll(',', '.')),
                    double.parse(lngText.replaceAll(',', '.')),
                  ),
                );
              },
              child: const Text('Adicionar'),
            ),
          ],
        );
      },
    );
    latController.dispose();
    lngController.dispose();
    if (!mounted) return;
    if (input == null) return;

    await _pointRepository.addPoint(
      surveyId: surveyId,
      lat: input.latitude,
      lng: input.longitude,
      // Coordenada digitada/escolhida no mapa não tem precisão medida.
      accuracy: null,
      source: 'manual',
    );
    await _loadPoints(surveyId);
  }

  /// Valida faixa e conversão. A visível ao usuário é sempre em pt-BR.
  String? _validateCoordinate(
    String? value,
    double min,
    double max,
    String label,
  ) {
    final String text = (value ?? '').trim().replaceAll(',', '.');
    if (text.isEmpty) return 'Informe a $label.';
    final double? parsed = double.tryParse(text);
    if (parsed == null) return '$label inválida.';
    if (parsed < min || parsed > max) {
      return 'A $label deve estar entre $min e $max.';
    }
    return null;
  }

  Future<void> _openNotes() async {
    final String? surveyId = _requireSurveyId();
    if (surveyId == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotesScreen(surveyId: surveyId),
      ),
    );
  }

  Future<void> _openPhotos() async {
    final String? surveyId = _requireSurveyId();
    if (surveyId == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoScreen(surveyId: surveyId),
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: _colorSurface,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            height: 20 / 14,
          ),
        ),
        backgroundColor: _colorText,
      ),
    );
  }

  /// Confirma e registra a finalização do levantamento ativo.
  Future<void> _confirmFinalize() async {
    final String? surveyId = _surveyId;
    if (surveyId == null) {
      _showMessage('Nenhum levantamento ativo para finalizar.');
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
    if (!mounted) return;

    _showMessage('Levantamento finalizado com sucesso.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final MeasurementResult measurement = _measurement;
    final List<LatLng> latLngs = _latLngs;

    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          // 16 px de margem lateral vem do print 3.
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              _MeasureHeader(pointCount: _points.length),
              const SizedBox(height: 16),
              const _GpsWarningBanner(),
              const SizedBox(height: 16),
              if (_isLocating) ...[
                const _LocatingBanner(),
                const SizedBox(height: 16),
              ],
              if (_isWalking) ...[
                _WalkingBanner(pointCount: _walkPointCount),
                const SizedBox(height: 16),
              ],
              _SurveyMap(
                points: latLngs,
                mapController: _mapController,
                onMapReady: _onMapReady,
                currentLocation: _currentPosition == null
                    ? null
                    : LatLng(
                        _currentPosition!.latitude,
                        _currentPosition!.longitude,
                      ),
                onMapTap: (LatLng point) =>
                    _openCoordinateDialog(initial: point),
              ),
              const SizedBox(height: 16),
              _ResultsCard(measurement: measurement),
              const SizedBox(height: 16),
              _ActionButtonRow(
                firstLabel: _isLocating ? 'Localizando...' : '+ Coletar ponto',
                firstIcon: Icons.my_location,
                onFirst: _collectGpsPoint,
                secondLabel: 'Finalizar',
                onSecond: _confirmFinalize,
              ),
              const SizedBox(height: 12),
              _ActionButtonRow(
                firstLabel: 'Registrar anotações',
                onFirst: _openNotes,
                secondLabel: 'Fotografar',
                onSecond: _openPhotos,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: _ActionButton(
                  label: _isWalking
                      ? 'Parar caminhamento'
                      : 'Iniciar caminhamento',
                  icon: _isWalking ? Icons.stop : Icons.directions_walk,
                  onPressed: _isWalking ? _stopWalking : _startWalking,
                ),
              ),
              if (_survey?.status == SurveyStatus.finished) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: _ActionButton(
                    label: 'Ver pontos no mapa',
                    icon: Icons.map_outlined,
                    onPressed: _openMapView,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Center(
                child: TextButton.icon(
                  onPressed: () => _openCoordinateDialog(),
                  style: TextButton.styleFrom(
                    foregroundColor: _colorSurface,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Inserir coordenadas manualmente'),
                ),
              ),
              const SizedBox(height: 20),
              _PointList(points: _points),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _MeasureHeader extends StatelessWidget {
  const _MeasureHeader({required this.pointCount});

  final int pointCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            onPressed: () => Navigator.maybeOf(context)?.pop(),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_left, color: _colorSurface, size: 24),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Medir terreno',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _colorSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Pontos por GPS, mapa ou entrada manual',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _colorSurface.withValues(alpha: 0.7),
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: const BoxDecoration(
            color: _colorSurface,
            borderRadius: BorderRadius.all(Radius.circular(13)),
          ),
          child: Text(
            '$pointCount pontos',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _colorPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _GpsWarningBanner extends StatelessWidget {
  const _GpsWarningBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _colorWarningBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: _colorWarningIcon,
            size: 20,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Coordenadas de GPS de smartphone não são topograficamente precisas. '
              'A precisão depende do dispositivo, do ambiente e do sinal GNSS.',
              style: TextStyle(
                color: _colorText,
                fontSize: 12,
                fontWeight: FontWeight.w400,
                height: 16 / 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LocatingBanner extends StatelessWidget {
  const _LocatingBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _colorPrimary,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Obtendo localização pelo GPS...',
              style: TextStyle(
                color: _colorText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner estático (sem animação) para não atrapalhar `pumpAndSettle` nos
/// testes; mostra que o modo de caminhamento está ativo e quantos pontos já
/// foram gravados.
class _WalkingBanner extends StatelessWidget {
  const _WalkingBanner({required this.pointCount});

  final int pointCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.directions_walk,
            color: _colorPrimary,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Caminhamento em andamento • $pointCount '
              '${pointCount == 1 ? 'ponto' : 'pontos'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _colorText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SurveyMap extends StatelessWidget {
  const _SurveyMap({
    required this.points,
    required this.mapController,
    required this.onMapReady,
    required this.onMapTap,
    this.currentLocation,
  });

  final List<LatLng> points;
  final MapController mapController;
  final VoidCallback onMapReady;
  final void Function(LatLng point) onMapTap;

  /// Posição real obtida por `geolocator`; quando presente, é o centro do mapa.
  final LatLng? currentLocation;

  static const double _height = 320;

  @override
  Widget build(BuildContext context) {
    final bool hasPoints = points.isNotEmpty;
    final List<Widget> layers = <Widget>[
      TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'geofield',
      ),
      if (hasPoints)
        PolygonLayer(
          polygons: [
            Polygon(
              points: points,
              color: _colorPrimary.withValues(alpha: 0.18),
              borderColor: _colorPrimary,
              borderStrokeWidth: 2,
            ),
          ],
        ),
      if (hasPoints)
        PolylineLayer(
          polylines: [
            Polyline(
              points: points,
              color: _colorPrimary,
              strokeWidth: 3,
            ),
          ],
        ),
      MarkerLayer(
        markers: [
          if (currentLocation != null)
            Marker(
              key: const ValueKey<String>('current-location-marker'),
              point: currentLocation!,
              width: 36,
              height: 36,
              child: const IgnorePointer(
                child: CircleAvatar(
                  backgroundColor: Color(0xFF2E7CF6),
                  radius: 16,
                  child: Icon(
                    Icons.my_location,
                    color: _colorSurface,
                    size: 18,
                  ),
                ),
              ),
            ),
          for (int i = 0; i < points.length; i++)
            Marker(
              point: points[i],
              width: 44,
              height: 44,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _pointName(i),
                    style: const TextStyle(
                      color: _colorText,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Container(
                    width: 14,
                    height: 14,
                    decoration: const BoxDecoration(
                      color: _colorPrimary,
                      shape: BoxShape.circle,
                      border: Border.fromBorderSide(
                        BorderSide(color: _colorSurface, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ];

    return Container(
      // ~320 px vem do print 3.
      height: _height,
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: FlutterMap(
        mapController: mapController,
        options: MapOptions(
          // Se a posição já chegou antes do primeiro build, ela é o centro
          // inicial. Caso contrário, o onMapReady move o controller depois.
          initialCenter: currentLocation ??
              (hasPoints ? points.last : const LatLng(0, 0)),
          initialZoom: currentLocation != null || hasPoints ? 16 : 2,
          initialCameraFit: currentLocation == null && hasPoints
              ? CameraFit.coordinates(
                  coordinates: points,
                  padding: const EdgeInsets.all(40),
                  maxZoom: 17,
                )
              : null,
          onMapReady: onMapReady,
          onTap: (_, LatLng point) => onMapTap(point),
        ),
        children: layers,
      ),
    );
  }
}

class _ResultsCard extends StatelessWidget {
  const _ResultsCard({required this.measurement});

  final MeasurementResult measurement;

  // Formatação manual em pt-BR, sem adicionar dependência de intl.
  String _format(double value, int digits) =>
      value.toStringAsFixed(digits).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final bool hasPoints = measurement.areaSquareMeters > 0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Área estimada',
                  style: TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hasPoints
                      ? '${_format(measurement.areaSquareMeters, 1)} m²'
                      : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hasPoints
                      ? '${_format(measurement.areaHectares, 3)} ha'
                      : '0 ha',
                  style: const TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Perímetro',
                  style: TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hasPoints
                      ? '${_format(measurement.perimeterMeters, 1)} m'
                      : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 20,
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

class _ActionButtonRow extends StatelessWidget {
  const _ActionButtonRow({
    required this.firstLabel,
    required this.onFirst,
    required this.secondLabel,
    required this.onSecond,
    this.firstIcon,
  });

  final String firstLabel;
  final VoidCallback onFirst;
  final String secondLabel;
  final VoidCallback onSecond;
  final IconData? firstIcon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            label: firstLabel,
            icon: firstIcon,
            onPressed: onFirst,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ActionButton(label: secondLabel, onPressed: onSecond),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    // Altura 56 e texto flexível evitam o "right overflowed by X pixels" em
    // telas estreitas: o rótulo pode quebrar em duas linhas em vez de estourar.
    return SizedBox(
      height: 56,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _colorSurface,
          foregroundColor: _colorPrimary,
          minimumSize: const Size.fromHeight(56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon!, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PointList extends StatelessWidget {
  const _PointList({required this.points});

  final List<SurveyPoint> points;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pontos coletados',
          style: TextStyle(
            color: _colorSurface,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        for (int i = 0; i < points.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Text(
                  _pointName(i),
                  style: const TextStyle(
                    color: _colorSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '• ${_pointCoordinates(points[i])}',
                        style: TextStyle(
                          color: _colorSurface.withValues(alpha: 0.7),
                          fontSize: 11,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _pointSourceLabel(points[i]),
                        style: TextStyle(
                          color: _colorSurface.withValues(alpha: 0.5),
                          fontSize: 10,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
