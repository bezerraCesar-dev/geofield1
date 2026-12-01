/// Definição explícita de um CRS suportado na importação.
class CrsInfo {
  const CrsInfo({
    required this.code,
    required this.label,
    required this.isProjected,
    required this.datum,
    required this.definition,
    this.utmZone,
    this.hemisphere = 'S',
    this.unit = 'meter',
  });

  final String code;
  final String label;
  final bool isProjected;
  final String datum;
  final String definition;
  final int? utmZone;
  final String hemisphere;
  final String unit;
}

/// Catálogo fixo dos CRS aceitos no MVP.
///
/// `proj4dart` traz apenas 4326/4269/3857 pré-registrados. As demais
/// definições abaixo são explícitas, registradas antes de qualquer conversão e
/// verificadas por testes com pontos de referência conhecidos.
class CrsCatalog {
  const CrsCatalog._();

  static const CrsInfo wgs84Geographic = CrsInfo(
    code: 'EPSG:4326',
    label: 'WGS 84 (latitude/longitude)',
    isProjected: false,
    datum: 'WGS84',
    definition: '+proj=longlat +datum=WGS84 +no_defs +type=crs',
  );

  static const CrsInfo sirgasGeographic = CrsInfo(
    code: 'EPSG:4674',
    label: 'SIRGAS 2000 (latitude/longitude, 2D)',
    isProjected: false,
    datum: 'SIRGAS 2000',
    definition:
        '+proj=longlat +ellps=GRS80 +towgs84=0,0,0,0,0,0,0 +no_defs +type=crs',
  );

  static List<CrsInfo> get all => <CrsInfo>[
        wgs84Geographic,
        sirgasGeographic,
        for (int zone = 18; zone <= 25; zone++) ...<CrsInfo>[
          CrsInfo(
            code: 'EPSG:${32700 + zone}',
            label: 'UTM WGS 84 · fuso $zone Sul',
            isProjected: true,
            datum: 'WGS84',
            utmZone: zone,
            definition:
                '+proj=utm +zone=$zone +south +datum=WGS84 +units=m +no_defs +type=crs',
          ),
          CrsInfo(
            code: 'EPSG:${31960 + zone}',
            label: 'UTM SIRGAS 2000 · fuso $zone Sul',
            isProjected: true,
            datum: 'SIRGAS 2000',
            utmZone: zone,
            definition:
                '+proj=utm +zone=$zone +south +ellps=GRS80 '
                '+towgs84=0,0,0,0,0,0,0 +units=m +no_defs +type=crs',
          ),
        ],
      ];

  static CrsInfo? find(String code) {
    final String normalized = code.trim().toUpperCase();
    for (final CrsInfo info in all) {
      if (info.code == normalized) return info;
    }
    return null;
  }

  static bool isSupported(String code) => find(code) != null;
}

class UnsupportedCrsException implements Exception {
  const UnsupportedCrsException(this.code);

  final String code;

  @override
  String toString() => 'CRS não suportado: $code';
}

class CrsTransformException implements Exception {
  const CrsTransformException(this.message);

  final String message;

  @override
  String toString() => message;
}
