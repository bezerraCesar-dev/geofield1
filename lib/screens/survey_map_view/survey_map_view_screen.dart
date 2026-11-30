import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/point.dart';
import '../../models/survey.dart';
import '../../services/geo_calculation_service.dart';

// Tokens de DESIGN.md.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorSurface = Color(0xFFFFFFFF);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);

/// Mesmo azul usado no marcador de posição atual em Medir terreno; valor
/// proveniente do print, registrado aqui conforme a regra do DESIGN.md.
const Color _colorGpsMarker = Color(0xFF2E7CF6);

/// Tela somente de leitura: mostra no mapa os pontos de um levantamento
/// já registrado, na ordem em que foram coletados.
class SurveyMapViewScreen extends StatefulWidget {
  const SurveyMapViewScreen({
    super.key,
    required this.surveyId,
    required this.surveyName,
    this.surveyRepository,
    this.pointRepository,
  });

  final String surveyId;
  final String surveyName;
  final SurveyRepository? surveyRepository;
  final PointRepository? pointRepository;

  @override
  State<SurveyMapViewScreen> createState() => _SurveyMapViewScreenState();
}

class _SurveyMapViewScreenState extends State<SurveyMapViewScreen> {
  late final SurveyRepository _surveyRepository;
  late final PointRepository _pointRepository;

  Survey? _survey;
  List<SurveyPoint> _points = const <SurveyPoint>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _surveyRepository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    _pointRepository = widget.pointRepository ?? PointRepository(appDatabase);
    unawaited(_load());
  }

  Future<void> _load() async {
    final Survey? survey = await _surveyRepository.getSurveyById(widget.surveyId);
    final List<SurveyPoint> points =
        await _pointRepository.watchPointsBySurvey(widget.surveyId).first;
    if (!mounted) return;
    setState(() {
      _survey = survey;
      _points = points;
      _isLoading = false;
    });
  }

  String get _title => _survey?.name ?? widget.surveyName;

  List<LatLng> get _latLngs => _points
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final List<LatLng> points = _latLngs;
    final LatLng center = calculateCenter(points);

    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _MapHeader(
                title: _title,
                pointCount: _points.length,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _isLoading
                    ? const _LoadingMap()
                    : _ReadonlyMap(
                        points: points,
                        center: center,
                      ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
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
                pointCount == 1 ? '1 ponto no mapa' : '$pointCount pontos no mapa',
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
    required this.center,
  });

  final List<LatLng> points;
  final LatLng center;

  @override
  Widget build(BuildContext context) {
    final List<Widget> layers = <Widget>[
      TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'geofield',
      ),
      if (points.length >= 3)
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
      if (points.length >= 2)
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
          for (int index = 0; index < points.length; index++)
            Marker(
              key: ValueKey<String>('survey-point-$index'),
              point: points[index],
              width: 36,
              height: 36,
              child: const IgnorePointer(
                child: CircleAvatar(
                  backgroundColor: _colorGpsMarker,
                  radius: 16,
                  child: Icon(
                    Icons.place,
                    color: _colorSurface,
                    size: 18,
                  ),
                ),
              ),
            ),
        ],
      ),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: center,
              initialZoom: points.isEmpty ? 2 : 16,
            ),
            children: layers,
          ),
          if (points.isEmpty)
            const Positioned.fill(
              child: Center(
                child: _EmptyPointsLabel(),
              ),
            ),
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
