import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_offline_background_location/flutter_background_location.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:geofield/services/gps_capture_service.dart';

class _FakeAdapter extends BackgroundLocationAdapter {
  _FakeAdapter({
    this.recordsBuilder,
    this.throwMissingPlugin = false,
  });

  /// Registros criados no momento da leitura: o serviço filtra por timestamp
  /// posterior ao início do rastreamento, como faz o plugin real.
  final List<LocationRecord> Function()? recordsBuilder;
  final bool throwMissingPlugin;

  int configureCalls = 0;
  int initializeCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<void> configure(BackgroundLocationConfig config) async {
    configureCalls++;
    if (throwMissingPlugin) {
      throw MissingPluginException('plugin de localização ausente');
    }
  }

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<void> startTracking() async {
    startCalls++;
  }

  @override
  Future<void> stopTracking() async {
    stopCalls++;
  }

  @override
  Future<List<LocationRecord>> getLocations({int? sinceTimestamp}) async {
    final List<LocationRecord> source =
        recordsBuilder == null ? const <LocationRecord>[] : recordsBuilder!();
    return source
        .where(
          (record) =>
              sinceTimestamp == null || record.timestamp >= sinceTimestamp,
        )
        .toList();
  }
}

class _FakePermissions extends LocationPermissionRequester {
  _FakePermissions({required this.locationStatus});

  final PermissionStatus locationStatus;

  int locationRequests = 0;
  int notificationRequests = 0;
  int openSettingsCalls = 0;

  @override
  Future<PermissionStatus> requestLocation() async {
    locationRequests++;
    return locationStatus;
  }

  @override
  Future<PermissionStatus> requestNotification() async {
    notificationRequests++;
    return PermissionStatus.granted;
  }

  @override
  Future<bool> openSettings() async {
    openSettingsCalls++;
    return true;
  }
}

LocationRecord _record({
  required double latitude,
  required double longitude,
  required int timestamp,
  double? accuracy,
}) {
  return LocationRecord(
    id: timestamp,
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp,
    accuracy: accuracy,
    provider: 'gps',
  );
}

GpsCaptureService _service({
  required _FakeAdapter adapter,
  required _FakePermissions permissions,
  bool isAndroid = true,
}) {
  return GpsCaptureService(
    adapter: adapter,
    permissions: permissions,
    isAndroid: () => isAndroid,
    pollInterval: const Duration(milliseconds: 5),
    timeout: const Duration(milliseconds: 50),
  );
}

void main() {
  test('pede permissão, captura o registro mais recente e encerra o serviço',
      () async {
    final _FakeAdapter adapter = _FakeAdapter(
      recordsBuilder: () {
        final int now = DateTime.now().millisecondsSinceEpoch;
        return <LocationRecord>[
          _record(latitude: -8.0, longitude: -34.0, timestamp: now - 5000),
          _record(
            latitude: -8.1874,
            longitude: -34.9221,
            timestamp: now,
            accuracy: 4.5,
          ),
        ];
      },
    );
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.granted,
    );

    final LocationCaptureResult result =
        await _service(adapter: adapter, permissions: permissions)
            .captureCurrentPosition();

    expect(result.isSuccess, isTrue);
    expect(result.fix!.latitude, -8.1874);
    expect(result.fix!.longitude, -34.9221);
    expect(result.fix!.accuracy, 4.5);
    expect(result.fix!.provider, 'gps');
    expect(result.fix!.capturedAt.isUtc, isTrue);
    expect(permissions.locationRequests, 1);
    expect(permissions.notificationRequests, 1);
    expect(adapter.configureCalls, 1);
    expect(adapter.initializeCalls, 1);
    expect(adapter.startCalls, 1);
    expect(adapter.stopCalls, 1);
  });

  test('permissão negada não inicia o rastreamento', () async {
    final _FakeAdapter adapter = _FakeAdapter();
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.denied,
    );

    final LocationCaptureResult result =
        await _service(adapter: adapter, permissions: permissions)
            .captureCurrentPosition();

    expect(result.isSuccess, isFalse);
    expect(result.message, contains('Permissão de localização negada'));
    expect(result.canOpenSettings, isFalse);
    expect(adapter.startCalls, 0);
    expect(adapter.stopCalls, 0);
  });

  test('negação permanente oferece abertura das configurações', () async {
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.permanentlyDenied,
    );
    final GpsCaptureService service = _service(
      adapter: _FakeAdapter(),
      permissions: permissions,
    );

    final LocationCaptureResult result =
        await service.captureCurrentPosition();

    expect(result.canOpenSettings, isTrue);
    expect(result.message, contains('configurações do app'));
    expect(await service.openSettings(), isTrue);
    expect(permissions.openSettingsCalls, 1);
  });

  test('sem sinal de GPS falha, mas encerra o serviço', () async {
    final _FakeAdapter adapter = _FakeAdapter();
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.granted,
    );

    final LocationCaptureResult result =
        await _service(adapter: adapter, permissions: permissions)
            .captureCurrentPosition();

    expect(result.isSuccess, isFalse);
    expect(result.message, contains('Não foi possível obter o sinal de GPS'));
    expect(adapter.startCalls, 1);
    expect(adapter.stopCalls, 1);
  });

  test('plugin ausente retorna mensagem amigável e encerra o serviço', () async {
    final _FakeAdapter adapter = _FakeAdapter(throwMissingPlugin: true);
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.granted,
    );

    final LocationCaptureResult result =
        await _service(adapter: adapter, permissions: permissions)
            .captureCurrentPosition();

    expect(result.isSuccess, isFalse);
    expect(result.message, contains('indisponível neste dispositivo'));
    expect(adapter.stopCalls, 1);
  });

  test('fora do Android não pede permissão nem inicia o serviço', () async {
    final _FakeAdapter adapter = _FakeAdapter();
    final _FakePermissions permissions = _FakePermissions(
      locationStatus: PermissionStatus.granted,
    );

    final LocationCaptureResult result = await _service(
      adapter: adapter,
      permissions: permissions,
      isAndroid: false,
    ).captureCurrentPosition();

    expect(result.isSuccess, isFalse);
    expect(result.message, contains('apenas no Android'));
    expect(permissions.locationRequests, 0);
    expect(adapter.startCalls, 0);
  });
}
