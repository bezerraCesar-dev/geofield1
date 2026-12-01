import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/point.dart';
import '../../models/survey.dart';
import '../../services/geo_calculation_service.dart';
import '../../services/survey_measurement_service.dart';

// Tokens de DESIGN.md.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorSurface = Color(0xFFFFFFFF);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);

/// Azul dos marcadores de ponto no mapa somente de leitura; valor proveniente
/// do print, registrado aqui conforme a regra do DESIGN.md.
const Color _colorGpsMarker = Color(0xFF2E7CF6);

/// Zoom inicial aproximado para que o primeiro frame já mostre a extensão do
/// levantamento; o `CameraFit` refinado roda em `onMapReady`.
double initialZoomForPoints(List<LatLng> points) {
  if (points.isEmpty) return 2;
  if (points.length == 1) return 18;
  double north = points.first.latitude;
  double south = points.first.latitude;
  double east = points.first.longitude;
  double west = points.first.longitude;
  for (final LatLng point in points) {
    north = math.max(north, point.latitude);
    south = math.min(south, point.latitude);
    east = math.max(east, point.longitude);
    west = math.min(west, point.longitude);
  }
  final double span = math.max(north - south, east - west);
  if (span >= 1) return 4;
  if (span >= 0.1) return 10;
  if (span >= 0.01) return 13;
  if (span >= 0.001) return 15;
  return 17;
}

/// Tela somente de leitura: mostra no mapa os pontos de um levantamento
/// já registrado, na posição geográfica WGS84 convertida na importação, com
/// referência visual do código e das coordenadas de cada ponto.
class SurveyMapViewScreen extends StatefulWidget {
  const SurveyMapViewScreen({
    super.key,
    required this.surveyId,
    required this.surveyName,
    this.surveyRepository,
    this.pointRepository,
    this.measurementService = const SurveyMeasurementService(),
  });

  final String surveyId;
  final String surveyName;
  final SurveyRepository? surveyRepository;
  final PointRepository? pointRepository;
  final SurveyMeasurementService measurementService;

  @override
  State<SurveyMapViewScreen> createState() => _SurveyMapViewScreenState();
}

class _SurveyMapViewScreenState extends State<SurveyMapViewScreen> {
  late final SurveyRepository _surveyRepository;
  late final PointRepository _pointRepository;
  late final SurveyMeasurementService _measurementService;

  Survey? _survey;
  List<SurveyPoint> _points = const <SurveyPoint>[];
  List<LatLng> _coordinates = const <LatLng>[];
  LatLng _center = const LatLng(0, 0);
  double _initialZoom = 2;
  MeasurementResult? _measurement;
  bool _hasImportedPoints = false;
  bool _isLoading = true;
  bool _mapReady = false;
  int? _selectedPointIndex;

  /// Controller externo: o `FlutterMap` não descarta controllers injetados nesta
  /// versão, então o `dispose()` é feito por este State.
  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    _surveyRepository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    _pointRepository = widget.pointRepository ?? PointRepository(appDatabase);
    _measurementService = widget.measurementService;
    unawaited(_load());
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final Survey? survey = await _surveyRepository.getSurveyById(
      widget.surveyId,
    );
    final List<SurveyPoint> points = await _pointRepository
        .watchPointsBySurvey(widget.surveyId)
        .first;
    if (!mounted) return;

    final List<LatLng> coordinates = points
        .map((point) => LatLng(point.latitude, point.longitude))
        .toList(growable: false);

    setState(() {
      _survey = survey;
      _points = points;
      _coordinates = coordinates;
      _center = calculateCenter(coordinates);
      _initialZoom = initialZoomForPoints(coordinates);
      _measurement = points.isEmpty
          ? null
          : _measurementService.measure(points);
      _hasImportedPoints = points.any(
        (point) => point.source == PointSource.imported,
      );
      _isLoading = false;
    });
    _fitMapToPoints();
  }

  void _onMapReady() {
    _mapReady = true;
    _fitMapToPoints();
  }

  /// Enquadra todos os pontos sempre que o mapa e os dados estiverem prontos.
  /// O `CameraFit.coordinates` usa as próprias coordenadas WGS84, sem aplicar
  /// qualquer conversão adicional: o que está no banco é o que aparece no mapa.
  void _fitMapToPoints() {
    if (!_mapReady || !mounted || _points.isEmpty) return;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: _coordinates,
        padding: const EdgeInsets.all(48),
        maxZoom: 18,
      ),
    );
  }

  void _selectPoint(int index) {
    if (!mounted) return;
    setState(() => _selectedPointIndex = index);
  }

  String get _title => _survey?.name ?? widget.surveyName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _MapHeader(title: _title, pointCount: _points.length),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _isLoading
                    ? const _LoadingMap()
                    : _ReadonlyMap(
                        points: _points,
                        coordinates: _coordinates,
                        center: _center,
                        initialZoom: _initialZoom,
                        selectedIndex: _selectedPointIndex,
                        mapController: _mapController,
                        onMapReady: _onMapReady,
                        onPointTap: _selectPoint,
                        onClearSelection: () {
                          if (!mounted) return;
                          setState(() => _selectedPointIndex = null);
                        },
                      ),
              ),
            ),
            if (!_isLoading && _points.isNotEmpty) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _MeasurementInfo(measurement: _measurement!),
              ),
              if (_hasImportedPoints) ...[
                const SizedBox(height: 8),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _CoordinateOriginNotice(),
                ),
              ],
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _MeasurementInfo extends StatelessWidget {
  const _MeasurementInfo({required this.measurement});

  final MeasurementResult measurement;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Método: ${measurement.method.label}',
            style: const TextStyle(
              color: _colorText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          for (final MeasurementIssue issue in measurement.issues) ...[
            const SizedBox(height: 4),
            Text(
              issue.message,
              style: const TextStyle(
                color: _colorSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CoordinateOriginNotice extends StatelessWidget {
  const _CoordinateOriginNotice();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Pontos importados exibidos em WGS84. As coordenadas originais '
      'continuam disponíveis no CSV.',
      style: const TextStyle(
        color: _colorSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w400,
      ),
    );
  }
}

class _MapHeader extends StatelessWidget {
  const _MapHeader({required this.title, required this.pointCount});

  final String title;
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
            icon: const Icon(Icons.chevron_left, color: _colorText, size: 24),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _colorText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                pointCount == 1
                    ? '1 ponto no mapa'
                    : '$pointCount pontos no mapa',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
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

class _LoadingMap extends StatelessWidget {
  const _LoadingMap();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Center(
        child: Text(
          'Carregando pontos do levantamento...',
          style: TextStyle(
            color: _colorSecondary,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _ReadonlyMap extends StatelessWidget {
  const _ReadonlyMap({
    required this.points,
    required this.coordinates,
    required this.center,
    required this.initialZoom,
    required this.selectedIndex,
    required this.mapController,
    required this.onMapReady,
    required this.onPointTap,
    required this.onClearSelection,
  });

  final List<SurveyPoint> points;
  final List<LatLng> coordinates;
  final LatLng center;
  final double initialZoom;
  final int? selectedIndex;
  final MapController mapController;
  final VoidCallback onMapReady;
  final void Function(int index) onPointTap;
  final VoidCallback onClearSelection;

  @override
  Widget build(BuildContext context) {
    final List<Widget> layers = <Widget>[
      TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'geofield',
      ),
      if (coordinates.length >= 3)
        PolygonLayer(
          polygons: [
            Polygon(
              points: coordinates,
              color: _colorPrimary.withValues(alpha: 0.18),
              borderColor: _colorPrimary,
              borderStrokeWidth: 2,
            ),
          ],
        ),
      if (coordinates.length >= 2)
        PolylineLayer(
          polylines: [
            Polyline(points: coordinates, color: _colorPrimary, strokeWidth: 3),
          ],
        ),
      MarkerLayer(
        markers: [
          for (int index = 0; index < points.length; index++)
            Marker(
              key: ValueKey<String>('survey-point-${points[index].id}'),
              point: coordinates[index],
              width: 44,
              height: 54,
              // A ponta do ícone fica exatamente sobre a coordenada WGS84.
              alignment: Alignment.bottomCenter,
              child: GestureDetector(
                key: ValueKey<String>('survey-point-tap-$index'),
                onTap: () => onPointTap(index),
                child: _PointMarker(
                  label: pointLabel(points[index], index),
                  selected: selectedIndex == index,
                ),
              ),
            ),
        ],
      ),
    ];

    final SurveyPoint? selected = selectedIndex == null
        ? null
        : points[selectedIndex!];

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: initialZoom,
              onMapReady: onMapReady,
            ),
            children: layers,
          ),
          if (coordinates.isEmpty)
            const Positioned.fill(child: Center(child: _EmptyPointsLabel())),
          if (selected != null && selectedIndex != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _SelectedPointCard(
                point: selected,
                index: selectedIndex!,
                onClose: onClearSelection,
              ),
            ),
        ],
      ),
    );
  }
}

/// Código do ponto informado pelo equipamento, quando existe; caso contrário,
/// usa a sequência importada ou a posição na listagem.
String pointLabel(SurveyPoint point, int index) {
  final String? code = point.pointCode ?? point.pointId;
  if (code != null && code.trim().isNotEmpty) return code.trim();
  if (point.sequence > 0) {
    return 'P${point.sequence.toString().padLeft(2, '0')}';
  }
  return 'P${(index + 1).toString().padLeft(2, '0')}';
}

/// 7 casas decimais ≈ 1 cm na latitude, preservando a precisão informada pelo
/// arquivo profissional sem poluir a leitura com todos os dígitos do double.
String formatCoordinate(double value) => value.toStringAsFixed(7);

class _PointMarker extends StatelessWidget {
  const _PointMarker({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? _colorPrimary : _colorSurface,
            borderRadius: BorderRadius.circular(6),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x33000000), blurRadius: 4),
            ],
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: selected ? _colorSurface : _colorText,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Icon(
          Icons.place,
          color: selected ? _colorPrimary : _colorGpsMarker,
          size: 30,
        ),
      ],
    );
  }
}

class _SelectedPointCard extends StatelessWidget {
  const _SelectedPointCard({
    required this.point,
    required this.index,
    required this.onClose,
  });

  final SurveyPoint point;
  final int index;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final String? easting = point.originalEasting == null
        ? null
        : formatCoordinate(point.originalEasting!);
    final String? northing = point.originalNorthing == null
        ? null
        : formatCoordinate(point.originalNorthing!);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x33000000), blurRadius: 8),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${pointLabel(point, index)} · ${point.source == PointSource.imported ? 'importado' : 'registrado'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: onClose,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: const Icon(Icons.close, color: _colorSecondary, size: 18),
              ),
            ],
          ),
          Text(
            'Latitude: ${formatCoordinate(point.latitude)}',
            style: const TextStyle(
              color: _colorText,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            'Longitude: ${formatCoordinate(point.longitude)}',
            style: const TextStyle(
              color: _colorText,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'WGS84 (coordenada exibida no mapa)',
            style: TextStyle(
              color: _colorSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w400,
            ),
          ),
          if (point.sourceCrs != null && point.sourceCrs!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'CRS de origem: ${point.sourceCrs}',
              style: const TextStyle(
                color: _colorSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
          if (easting != null && northing != null) ...[
            const SizedBox(height: 4),
            Text(
              'Original: E $easting / N $northing',
              style: const TextStyle(
                color: _colorSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
          if (point.description != null && point.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              point.description!,
              style: const TextStyle(
                color: _colorSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyPointsLabel extends StatelessWidget {
  const _EmptyPointsLabel();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: _colorSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Text(
        'Nenhum ponto registrado neste levantamento',
        style: TextStyle(
          color: _colorText,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
