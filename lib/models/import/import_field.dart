/// Colunas lógicas que o importador sabe interpretar.
enum ImportField {
  easting,
  northing,
  latitude,
  longitude,
  elevation,
  pointCode,
  pointId,
  sequence,
  description,
  accuracy,
  quality,
}

extension ImportFieldInfo on ImportField {
  String get label => switch (this) {
        ImportField.easting => 'Este / X',
        ImportField.northing => 'Norte / Y',
        ImportField.latitude => 'Latitude',
        ImportField.longitude => 'Longitude',
        ImportField.elevation => 'Elevação / cota',
        ImportField.pointCode => 'Código do ponto',
        ImportField.pointId => 'Identificador do ponto',
        ImportField.sequence => 'Sequência / ordem',
        ImportField.description => 'Descrição',
        ImportField.accuracy => 'Precisão declarada',
        ImportField.quality => 'Qualidade declarada',
      };

  String get jsonKey => name;

  static ImportField? fromJsonKey(String value) {
    for (final ImportField field in ImportField.values) {
      if (field.jsonKey == value) return field;
    }
    return null;
  }
}
