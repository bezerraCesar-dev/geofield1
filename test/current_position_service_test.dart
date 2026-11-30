import 'package:geolocator/geolocator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:geofield/services/current_position_service.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  _FakeGeolocator({
    required this.serviceEnabled,
    required this.checkResult,
    required this.position,
    this.requestResult,
  });

  final bool serviceEnabled;
  final LocationPermission checkResult;
  final LocationPermission? requestResult;
  final Position position;

  final List<String> calls = <String>[];
  LocationSettings? streamSettings;

  @override
  Future<bool> isLocationServiceEnabled() async {
    calls.add('isLocationServiceEnabled');
    return serviceEnabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('checkPermission');
    return checkResult;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('requestPermission');
    return requestResult ?? checkResult;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    calls.add('getCurrentPosition');
    return position;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) async* {
    calls.add('getPositionStream');
    streamSettings = locationSettings;
    yield position;
  }

  @override
  Future<bool> openAppSettings() async {
    calls.add('openAppSettings');
    return true;
  }
}

Position _position() {
  return Position(
    latitude: -8.1874,
    longitude: -34.9221,
    timestamp: DateTime.utc(2026, 2, 3, 14, 30),
    accuracy: 4.5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void main() {
  late GeolocatorPlatform original;

  setUp(() {
    original = GeolocatorPlatform.instance;
  });

  tearDown(() {
    GeolocatorPlatform.instance = original;
  });

  test('serviço ativo e permissão concedida lê a posição atual', () async {
    final _FakeGeolocator platform = _FakeGeolocator(
      serviceEnabled: true,
      checkResult: LocationPermission.whileInUse,
      position: _position(),
    );
    GeolocatorPlatform.instance = platform;
    final GeolocatorCurrentPositionService service =
        GeolocatorCurrentPositionService();

    final result = await service.readCurrentPosition();

    expect(result.isSuccess, isTrue);
    expect(result.position!.latitude, -8.1874);
    expect(result.position!.longitude, -34.9221);
    expect(result.position!.accuracy, 4.5);
    expect(result.position!.timestamp, DateTime.utc(2026, 2, 3, 14, 30));
    expect(
      platform.calls,
      <String>[
        'isLocationServiceEnabled',
        'checkPermission',
        'getCurrentPosition',
      ],
    );
  });

  test('permissão negada é solicitada antes da leitura', () async {
    final _FakeGeolocator platform = _FakeGeolocator(
      serviceEnabled: true,
      checkResult: LocationPermission.denied,
      requestResult: LocationPermission.whileInUse,
      position: _position(),
    );
    GeolocatorPlatform.instance = platform;
    final GeolocatorCurrentPositionService service =
        GeolocatorCurrentPositionService();

    final result = await service.readCurrentPosition();

    expect(result.isSuccess, isTrue);
    expect(
      platform.calls,
      <String>[
        'isLocationServiceEnabled',
        'checkPermission',
        'requestPermission',
        'getCurrentPosition',
      ],
    );
  });

  test('permissão negada permanentemente avisa e abre configurações', () async {
    final _FakeGeolocator platform = _FakeGeolocator(
      serviceEnabled: true,
      checkResult: LocationPermission.deniedForever,
      position: _position(),
    );
    GeolocatorPlatform.instance = platform;
    final GeolocatorCurrentPositionService service =
        GeolocatorCurrentPositionService();

    final result = await service.readCurrentPosition();

    expect(result.position, isNull);
    expect(result.canOpenSettings, isTrue);
    expect(result.message, contains('configurações do app'));
    expect(platform.calls, <String>[
      'isLocationServiceEnabled',
      'checkPermission',
    ]);

    expect(await service.openSettings(), isTrue);
    expect(platform.calls.last, 'openAppSettings');
  });

  test('serviço de localização desativado não tenta ler posição', () async {
    final _FakeGeolocator platform = _FakeGeolocator(
      serviceEnabled: false,
      checkResult: LocationPermission.whileInUse,
      position: _position(),
    );
    GeolocatorPlatform.instance = platform;
    final GeolocatorCurrentPositionService service =
        GeolocatorCurrentPositionService();

    final result = await service.readCurrentPosition();

    expect(result.position, isNull);
    expect(result.message, contains('Localização desativada'));
    expect(platform.calls, <String>['isLocationServiceEnabled']);
  });

  test('stream de caminhamento usa alta precisão e filtro de 5 metros',
      () async {
    final _FakeGeolocator platform = _FakeGeolocator(
      serviceEnabled: true,
      checkResult: LocationPermission.whileInUse,
      position: _position(),
    );
    GeolocatorPlatform.instance = platform;
    final GeolocatorCurrentPositionService service =
        GeolocatorCurrentPositionService();

    final List<Position> positions =
        await service.getPositionStream().take(1).toList();

    expect(positions.single.latitude, -8.1874);
    expect(
      platform.calls,
      <String>[
        'isLocationServiceEnabled',
        'checkPermission',
        'getPositionStream',
      ],
    );
    expect(platform.streamSettings!.accuracy, LocationAccuracy.high);
    expect(platform.streamSettings!.distanceFilter, 5);
  });
}
