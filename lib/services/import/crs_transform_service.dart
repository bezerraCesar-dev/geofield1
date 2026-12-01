import 'package:proj4dart/proj4dart.dart';

import 'crs_catalog.dart';

/// Resultado de uma conversão para WGS84 geográfico.
class Wgs84Coordinate {
  const Wgs84Coordinate({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Converte coordenadas confirmadas pelo usuário para WGS84.
///
/// As coordenadas originais não são alteradas: este serviço apenas produz o
/// par geográfico usado no mapa e na sincronização. Nenhuma precisão adicional
/// é atribuída às coordenadas importadas.
class CrsTransformService {
  CrsTransformService({bool registerOnConstruction = true}) {
    if (registerOnConstruction) registerDefinitions();
  }

  static bool _registered = false;

  /// Registro explícito e idempotente. `EPSG:4326` usa a projeção protegida
  /// da própria biblioteca e nunca é sobrescrita.
  static void registerDefinitions() {
    if (_registered) return;
    for (final CrsInfo info in CrsCatalog.all) {
      if (info.code == CrsCatalog.wgs84Geographic.code) continue;
      Projection.add(info.code, info.definition);
    }
    _registered = true;
  }

  static Projection _projection(String code) {
    final CrsInfo? info = CrsCatalog.find(code);
    if (info == null) throw UnsupportedCrsException(code);
    if (info.code == CrsCatalog.wgs84Geographic.code) return Projection.WGS84;
    return Projection.get(info.code) ?? Projection.add(info.code, info.definition);
  }

  /// [x] é Este ou longitude; [y] é Norte ou latitude.
  Wgs84Coordinate toWgs84({
    required String crsCode,
    required double x,
    required double y,
  }) {
    if (!x.isFinite || !y.isFinite) {
      throw const CrsTransformException('Coordenada inválida (não finita).');
    }
    final CrsInfo info = _validatedInfo(crsCode);
    _validateRanges(info, x, y);

    final Point converted = _projection(info.code).transform(
      Projection.WGS84,
      Point(x: x, y: y),
    );
    return _checkedResult(converted);
  }

  /// Conversão inversa, usada nos testes de ida e volta e em futuras
  /// exportações no CRS de origem.
  ({double x, double y}) fromWgs84({
    required String crsCode,
    required double latitude,
    required double longitude,
  }) {
    if (!latitude.isFinite || !longitude.isFinite) {
      throw const CrsTransformException('Coordenada inválida (não finita).');
    }
    final CrsInfo info = _validatedInfo(crsCode);
    final Point converted = Projection.WGS84.transform(
      _projection(info.code),
      Point(x: longitude, y: latitude),
    );
    if (!converted.x.isFinite || !converted.y.isFinite) {
      throw const CrsTransformException('Falha na conversão do CRS.');
    }
    return (x: converted.x, y: converted.y);
  }

  CrsInfo _validatedInfo(String crsCode) {
    final CrsInfo? info = CrsCatalog.find(crsCode);
    if (info == null) throw UnsupportedCrsException(crsCode);
    return info;
  }

  void _validateRanges(CrsInfo info, double x, double y) {
    if (!info.isProjected) {
      // Em longlat, x = longitude e y = latitude para proj4dart.
      if (y < -90 || y > 90) {
        throw const CrsTransformException('Latitude fora da faixa -90 a 90.');
      }
      if (x < -180 || x > 180) {
        throw const CrsTransformException(
          'Longitude fora da faixa -180 a 180.',
        );
      }
      return;
    }
    // Faixas amplas o suficiente para fusos 18S–25S e zonas limítrofes.
    if (x < 0 || x > 1000000) {
      throw const CrsTransformException('Este (E) fora da faixa esperada.');
    }
    if (y < 0 || y > 10000000) {
      throw const CrsTransformException('Norte (N) fora da faixa esperada.');
    }
  }

  Wgs84Coordinate _checkedResult(Point converted) {
    if (!converted.x.isFinite || !converted.y.isFinite) {
      throw const CrsTransformException('Falha na conversão para WGS84.');
    }
    final double latitude = converted.y;
    final double longitude = converted.x;
    if (latitude < -90.000001 || latitude > 90.000001) {
      throw const CrsTransformException('Latitude convertida fora da faixa.');
    }
    if (longitude < -180.000001 || longitude > 180.000001) {
      throw const CrsTransformException('Longitude convertida fora da faixa.');
    }
    return Wgs84Coordinate(latitude: latitude, longitude: longitude);
  }
}
