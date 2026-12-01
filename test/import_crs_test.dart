import 'package:flutter_test/flutter_test.dart';
import 'package:geofield/services/import/crs_catalog.dart';
import 'package:geofield/services/import/crs_transform_service.dart';

void main() {
  final CrsTransformService service = CrsTransformService();

  test('catálogo contém apenas os CRS acordados', () {
    expect(
      CrsCatalog.all.map((info) => info.code).toList(),
      <String>[
        'EPSG:4326',
        'EPSG:4674',
        for (int zone = 18; zone <= 25; zone++) ...<String>[
          'EPSG:${32700 + zone}',
          'EPSG:${31960 + zone}',
        ],
      ],
    );
    expect(CrsCatalog.isSupported('EPSG:3857'), isFalse);
  });

  test('CRS geográficos preservam latitude/longitude', () {
    for (final String code in <String>['EPSG:4326', 'EPSG:4674']) {
      final Wgs84Coordinate converted = service.toWgs84(
        crsCode: code,
        x: -34.9,
        y: -8.05,
      );
      expect(converted.latitude, closeTo(-8.05, 1e-9));
      expect(converted.longitude, closeTo(-34.9, 1e-9));
    }
  });

  test('meridianos centrais dos fusos 18S a 25S geram E=500000 no equador', () {
    for (int zone = 18; zone <= 25; zone++) {
      final double centralMeridian = 6 * zone - 183;
      for (final String code in <String>[
        'EPSG:${32700 + zone}',
        'EPSG:${31960 + zone}',
      ]) {
        final ({double x, double y}) projected = service.fromWgs84(
          crsCode: code,
          latitude: 0,
          longitude: centralMeridian,
        );
        expect(projected.x, closeTo(500000, 1e-3), reason: code);
        expect(projected.y, closeTo(10000000, 1e-3), reason: code);

        final Wgs84Coordinate back = service.toWgs84(
          crsCode: code,
          x: projected.x,
          y: projected.y,
        );
        expect(back.latitude, closeTo(0, 1e-9), reason: code);
        expect(
          back.longitude,
          closeTo(centralMeridian, 1e-9),
          reason: code,
        );
      }
    }
  });

  test('ida e volta em cada fuso preserva coordenadas dentro da tolerância', () {
    for (int zone = 18; zone <= 25; zone++) {
      final double longitude = 6 * zone - 183;
      for (final String code in <String>[
        'EPSG:${32700 + zone}',
        'EPSG:${31960 + zone}',
      ]) {
        final ({double x, double y}) projected = service.fromWgs84(
          crsCode: code,
          latitude: -8.05,
          longitude: longitude,
        );
        final Wgs84Coordinate back = service.toWgs84(
          crsCode: code,
          x: projected.x,
          y: projected.y,
        );
        expect(back.latitude, closeTo(-8.05, 1e-7), reason: code);
        expect(back.longitude, closeTo(longitude, 1e-7), reason: code);
      }
    }
  });

  test('CRS fora do catálogo e faixas inválidas são bloqueados', () {
    expect(
      () => service.toWgs84(crsCode: 'EPSG:3857', x: 0, y: 0),
      throwsA(isA<UnsupportedCrsException>()),
    );
    expect(
      () => service.toWgs84(crsCode: 'EPSG:4326', x: -181, y: 0),
      throwsA(isA<CrsTransformException>()),
    );
    expect(
      () => service.toWgs84(crsCode: 'EPSG:4326', x: 0, y: 91),
      throwsA(isA<CrsTransformException>()),
    );
  });
}
