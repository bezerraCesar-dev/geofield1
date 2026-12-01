import 'package:equatable/equatable.dart';

import 'import_field.dart';

/// Ordem em que as coordenadas aparecem no arquivo.
enum CoordinateOrder {
  eastNorth,
  northEast,
  latLon,
  lonLat,
}

extension CoordinateOrderInfo on CoordinateOrder {
  bool get isProjected =>
      this == CoordinateOrder.eastNorth || this == CoordinateOrder.northEast;

  bool get isGeographic =>
      this == CoordinateOrder.latLon || this == CoordinateOrder.lonLat;

  String get label => switch (this) {
        CoordinateOrder.eastNorth => 'Este / Norte',
        CoordinateOrder.northEast => 'Norte / Este',
        CoordinateOrder.latLon => 'Latitude / Longitude',
        CoordinateOrder.lonLat => 'Longitude / Latitude',
      };

  String get jsonName => name;

  static CoordinateOrder? fromJsonName(String value) {
    for (final CoordinateOrder order in CoordinateOrder.values) {
      if (order.jsonName == value) return order;
    }
    return null;
  }
}

/// Parâmetros confirmados pelo usuário para interpretar um arquivo.
///
/// A detecção automática apenas sugere valores; a instância criada pela UI
/// representa a confirmação explícita do usuário.
class ImportSettings extends Equatable {
  const ImportSettings({
    required this.delimiter,
    required this.hasHeader,
    required this.encoding,
    required this.decimalSeparator,
    required this.coordinateOrder,
    required this.crsCode,
    required this.unit,
    required this.useSequenceColumn,
    required this.columnMapping,
    this.datum,
    this.utmZone,
    this.hemisphere,
  });

  final String delimiter;
  final bool hasHeader;
  final String encoding;
  final String decimalSeparator;
  final CoordinateOrder coordinateOrder;
  final String crsCode;
  final String unit;
  final bool useSequenceColumn;
  final Map<ImportField, int> columnMapping;
  final String? datum;
  final int? utmZone;
  final String? hemisphere;

  bool get isProjected => coordinateOrder.isProjected;
  bool get isGeographic => coordinateOrder.isGeographic;

  ImportSettings copyWith({
    String? delimiter,
    bool? hasHeader,
    String? encoding,
    String? decimalSeparator,
    CoordinateOrder? coordinateOrder,
    String? crsCode,
    String? unit,
    bool? useSequenceColumn,
    Map<ImportField, int>? columnMapping,
    String? datum,
    int? utmZone,
    String? hemisphere,
    bool clearDatum = false,
    bool clearUtmZone = false,
    bool clearHemisphere = false,
  }) {
    return ImportSettings(
      delimiter: delimiter ?? this.delimiter,
      hasHeader: hasHeader ?? this.hasHeader,
      encoding: encoding ?? this.encoding,
      decimalSeparator: decimalSeparator ?? this.decimalSeparator,
      coordinateOrder: coordinateOrder ?? this.coordinateOrder,
      crsCode: crsCode ?? this.crsCode,
      unit: unit ?? this.unit,
      useSequenceColumn: useSequenceColumn ?? this.useSequenceColumn,
      columnMapping: columnMapping ?? this.columnMapping,
      datum: clearDatum ? null : (datum ?? this.datum),
      utmZone: clearUtmZone ? null : (utmZone ?? this.utmZone),
      hemisphere: clearHemisphere ? null : (hemisphere ?? this.hemisphere),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'delimiter': delimiter,
        'has_header': hasHeader,
        'encoding': encoding,
        'decimal_separator': decimalSeparator,
        'coordinate_order': coordinateOrder.jsonName,
        'crs_code': crsCode,
        'unit': unit,
        'use_sequence_column': useSequenceColumn,
        'datum': datum,
        'utm_zone': utmZone,
        'hemisphere': hemisphere,
        'column_mapping': columnMapping.map(
          (ImportField key, int value) =>
              MapEntry<String, int>(key.jsonKey, value),
        ),
      };

  factory ImportSettings.fromJson(Map<String, dynamic> json) {
    final Map<ImportField, int> mapping = <ImportField, int>{};
    final Object? rawMapping = json['column_mapping'];
    if (rawMapping is Map) {
      rawMapping.forEach((Object? key, Object? value) {
        final ImportField? field =
            key is String ? ImportFieldInfo.fromJsonKey(key) : null;
        final int? index = value is int
            ? value
            : value is num
                ? value.toInt()
                : null;
        if (field != null && index != null) mapping[field] = index;
      });
    }

    return ImportSettings(
      delimiter: (json['delimiter'] as String?) ?? ',',
      hasHeader: json['has_header'] as bool? ?? true,
      encoding: (json['encoding'] as String?) ?? 'utf8',
      decimalSeparator: (json['decimal_separator'] as String?) ?? '.',
      coordinateOrder: CoordinateOrderInfo.fromJsonName(
            (json['coordinate_order'] as String?) ?? '',
          ) ??
          CoordinateOrder.eastNorth,
      crsCode: (json['crs_code'] as String?) ?? 'EPSG:4326',
      unit: (json['unit'] as String?) ?? 'meter',
      useSequenceColumn: json['use_sequence_column'] as bool? ?? false,
      columnMapping: mapping,
      datum: json['datum'] as String?,
      utmZone: json['utm_zone'] as int?,
      hemisphere: json['hemisphere'] as String?,
    );
  }

  @override
  List<Object?> get props => <Object?>[
        delimiter,
        hasHeader,
        encoding,
        decimalSeparator,
        coordinateOrder,
        crsCode,
        unit,
        useSequenceColumn,
        Map<Object?, Object?>.unmodifiable(
          columnMapping.map(
            (ImportField key, int value) =>
                MapEntry<Object?, Object?>(key, value),
          ),
        ),
        datum,
        utmZone,
        hemisphere,
      ];
}
