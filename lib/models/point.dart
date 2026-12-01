import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';
import 'package:syncable/syncable.dart';

import '../data/app_database.dart';

/// Valores usados em [SurveyPoint.source].
class PointSource {
  const PointSource._();

  static const String manual = 'manual';
  static const String automatic = 'automatic';
  static const String imported = 'imported';
}

/// Ponto capturado dentro de um levantamento.
class SurveyPoint extends Equatable implements Syncable {
  const SurveyPoint({
    required this.id,
    required this.userId,
    required this.surveyId,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    required this.source,
    required this.capturedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
    this.sequence = 0,
    this.pointCode,
    this.pointId,
    this.description,
    this.elevation,
    this.originalLatitude,
    this.originalLongitude,
    this.originalEasting,
    this.originalNorthing,
    this.sourceCrs,
    this.sourceUnit,
    this.equipmentAccuracy,
    this.equipmentQuality,
    this.importBatchId,
    this.sourceRow,
  });

  factory SurveyPoint.fromJson(Map<String, dynamic> json) {
    return SurveyPoint(
      id: json['id'] as String,
      userId: json['user_id'] as String?,
      surveyId: json['survey_id'] as String,
      latitude: _parseDouble(json['latitude']),
      longitude: _parseDouble(json['longitude']),
      accuracy: _parseNullableDouble(json['accuracy']),
      source: json['source'] as String,
      capturedAt: _parseDate(json['captured_at']),
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      deleted: json['deleted'] as bool? ?? false,
      sequence: _parseInt(json['sequence']),
      pointCode: _parseNullableString(json['point_code']),
      pointId: _parseNullableString(json['point_id']),
      description: _parseNullableString(json['description']),
      elevation: _parseNullableDouble(json['elevation']),
      originalLatitude: _parseNullableDouble(json['original_latitude']),
      originalLongitude: _parseNullableDouble(json['original_longitude']),
      originalEasting: _parseNullableDouble(json['original_easting']),
      originalNorthing: _parseNullableDouble(json['original_northing']),
      sourceCrs: _parseNullableString(json['source_crs']),
      sourceUnit: _parseNullableString(json['source_unit']),
      equipmentAccuracy: _parseNullableDouble(json['equipment_accuracy']),
      equipmentQuality: _parseNullableString(json['equipment_quality']),
      importBatchId: _parseNullableString(json['import_batch_id']),
      sourceRow: _parseNullableInt(json['source_row']),
    );
  }

  @override
  final String id;
  @override
  final String? userId;
  final String surveyId;
  final double latitude;
  final double longitude;
  final double? accuracy;

  /// `manual`, `automatic` ou `imported`.
  final String source;
  final DateTime capturedAt;
  final DateTime createdAt;
  @override
  final DateTime updatedAt;
  @override
  final bool deleted;

  /// Ordem do vértice no levantamento. Pontos antigos usam 0.
  final int sequence;
  final String? pointCode;
  final String? pointId;
  final String? description;
  final double? elevation;

  /// Coordenadas geográficas originais, quando o arquivo era geográfico.
  final double? originalLatitude;
  final double? originalLongitude;

  /// Coordenadas projetadas originais, quando o arquivo era UTM.
  final double? originalEasting;
  final double? originalNorthing;
  final String? sourceCrs;
  final String? sourceUnit;
  final double? equipmentAccuracy;
  final String? equipmentQuality;
  final String? importBatchId;
  final int? sourceRow;

  /// Converte para o tipo geodésico usado pelos cálculos e pelo mapa.
  LatLng toLatLng() => LatLng(latitude, longitude);

  @override
  List<Object?> get props => <Object?>[
        id,
        userId,
        surveyId,
        latitude,
        longitude,
        accuracy,
        source,
        capturedAt,
        createdAt,
        updatedAt,
        deleted,
        sequence,
        pointCode,
        pointId,
        description,
        elevation,
        originalLatitude,
        originalLongitude,
        originalEasting,
        originalNorthing,
        sourceCrs,
        sourceUnit,
        equipmentAccuracy,
        equipmentQuality,
        importBatchId,
        sourceRow,
      ];

  @override
  bool get stringify => true;

  /// Chaves em snake_case para corresponder ao schema do Supabase.
  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'user_id': userId,
        'survey_id': surveyId,
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'source': source,
        'captured_at': capturedAt.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'deleted': deleted,
        'sequence': sequence,
        'point_code': pointCode,
        'point_id': pointId,
        'description': description,
        'elevation': elevation,
        'original_latitude': originalLatitude,
        'original_longitude': originalLongitude,
        'original_easting': originalEasting,
        'original_northing': originalNorthing,
        'source_crs': sourceCrs,
        'source_unit': sourceUnit,
        'equipment_accuracy': equipmentAccuracy,
        'equipment_quality': equipmentQuality,
        'import_batch_id': importBatchId,
        'source_row': sourceRow,
      };

  @override
  UpdateCompanion<SurveyPoint> toCompanion() {
    return PointsCompanion.insert(
      id: Value(id),
      userId: Value(userId),
      surveyId: surveyId,
      latitude: latitude,
      longitude: longitude,
      accuracy: Value(accuracy),
      source: source,
      capturedAt: capturedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deleted: Value(deleted),
      sequence: Value(sequence),
      pointCode: Value(pointCode),
      pointId: Value(pointId),
      description: Value(description),
      elevation: Value(elevation),
      originalLatitude: Value(originalLatitude),
      originalLongitude: Value(originalLongitude),
      originalEasting: Value(originalEasting),
      originalNorthing: Value(originalNorthing),
      sourceCrs: Value(sourceCrs),
      sourceUnit: Value(sourceUnit),
      equipmentAccuracy: Value(equipmentAccuracy),
      equipmentQuality: Value(equipmentQuality),
      importBatchId: Value(importBatchId),
      sourceRow: Value(sourceRow),
    );
  }
}

DateTime _parseDate(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value is String) return DateTime.parse(value).toUtc();
  throw FormatException('Data inválida recebida do backend.', value);
}

double _parseDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.parse(value);
  throw FormatException('Número inválido recebido do backend.', value);
}

double? _parseNullableDouble(Object? value) =>
    value == null ? null : _parseDouble(value);

int _parseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.parse(value);
  throw FormatException('Inteiro inválido recebido do backend.', value);
}

int? _parseNullableInt(Object? value) =>
    value == null ? null : _parseInt(value);

String? _parseNullableString(Object? value) => value?.toString();
