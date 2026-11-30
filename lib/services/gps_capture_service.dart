import 'dart:io';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_offline_background_location/flutter_background_location.dart';
import 'package:permission_handler/permission_handler.dart';

/// Posição recém-obtida pelo dispositivo.
class GpsFix {
  const GpsFix({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
    this.provider,
  });

  final double latitude;
  final double longitude;

  /// Raio de incerteza em metros, quando o dispositivo informa.
  final double? accuracy;

  /// Instante em que o dispositivo registrou a posição (UTC).
  final DateTime capturedAt;

  /// Provedor usado pelo Android (`gps`, `network`, `fused`).
  final String? provider;
}

/// Resultado de uma tentativa de captura: posição ou mensagem em pt-BR.
class LocationCaptureResult {
  const LocationCaptureResult._({
    this.fix,
    this.message,
    this.canOpenSettings = false,
  });

  factory LocationCaptureResult.success(GpsFix fix) =>
      LocationCaptureResult._(fix: fix);

  factory LocationCaptureResult.failure(
    String message, {
    bool canOpenSettings = false,
  }) =>
      LocationCaptureResult._(
        message: message,
        canOpenSettings: canOpenSettings,
      );

  final GpsFix? fix;
  final String? message;

  /// Indica se vale oferecer "Abrir configurações" ao usuário.
  final bool canOpenSettings;

  bool get isSuccess => fix != null;
}

/// Contrato usado pela tela de medição; permite testar sem abrir o GPS.
abstract class LocationCapture {
  const LocationCapture();

  Future<LocationCaptureResult> captureCurrentPosition();

  Future<bool> openSettings();
}

/// Abstração do plugin de localização em segundo plano.
abstract class BackgroundLocationAdapter {
  const BackgroundLocationAdapter();

  Future<void> configure(BackgroundLocationConfig config);

  Future<void> initialize();

  Future<void> startTracking();

  Future<void> stopTracking();

  /// Registros gravados a partir de [sinceTimestamp] (ms desde epoch).
  Future<List<LocationRecord>> getLocations({int? sinceTimestamp});
}

/// Implementação real sobre `flutter_offline_background_location`.
class PluginBackgroundLocationAdapter extends BackgroundLocationAdapter {
  PluginBackgroundLocationAdapter({FlutterBackgroundLocation? plugin})
      : _plugin = plugin ?? FlutterBackgroundLocation.instance;

  final FlutterBackgroundLocation _plugin;

  @override
  Future<void> configure(BackgroundLocationConfig config) =>
      _plugin.configure(config);

  @override
  Future<void> initialize() => _plugin.initialize();

  @override
  Future<void> startTracking() => _plugin.startTracking();

  @override
  Future<void> stopTracking() => _plugin.stopTracking();

  @override
  Future<List<LocationRecord>> getLocations({int? sinceTimestamp}) =>
      _plugin.getLocations(sinceTimestamp: sinceTimestamp);
}

/// Abstração das permissões pedidas ao usuário.
abstract class LocationPermissionRequester {
  const LocationPermissionRequester();

  Future<PermissionStatus> requestLocation();

  Future<PermissionStatus> requestNotification();

  Future<bool> openSettings();
}

/// Implementação real com `permission_handler`.
class DeviceLocationPermissionRequester extends LocationPermissionRequester {
  const DeviceLocationPermissionRequester();

  @override
  Future<PermissionStatus> requestLocation() =>
      Permission.locationWhenInUse.request();

  @override
  Future<PermissionStatus> requestNotification() async {
    // O foreground service do plugin precisa de POST_NOTIFICATIONS no
    // Android 13+. Em outras plataformas não há notificação de serviço.
    if (!Platform.isAndroid) return PermissionStatus.granted;
    return Permission.notification.request();
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

/// Captura a posição atual usando somente o plugin já previsto no stack.
///
/// O plugin não expõe stream nem leitura pontual: ele grava posições via
/// foreground service. Por isso a captura inicia o serviço, aguarda o primeiro
/// registro fresco e o encerra em seguida — sem `geolocator`.
class GpsCaptureService implements LocationCapture {
  GpsCaptureService({
    BackgroundLocationAdapter? adapter,
    LocationPermissionRequester? permissions,
    bool Function()? isAndroid,
    Duration? pollInterval,
    Duration? timeout,
  })  : _adapter = adapter ?? PluginBackgroundLocationAdapter(),
        _permissions = permissions ?? const DeviceLocationPermissionRequester(),
        _isAndroid = isAndroid ?? (() => Platform.isAndroid),
        _pollInterval = pollInterval ?? const Duration(milliseconds: 400),
        _timeout = timeout ?? const Duration(seconds: 45);

  final BackgroundLocationAdapter _adapter;
  final LocationPermissionRequester _permissions;
  final bool Function() _isAndroid;
  final Duration _pollInterval;
  final Duration _timeout;

  @override
  Future<LocationCaptureResult> captureCurrentPosition() async {
    if (!_isAndroid()) {
      return LocationCaptureResult.failure(
        'Captura automática disponível apenas no Android nesta versão. '
        'Use o mapa ou a entrada manual.',
      );
    }

    final PermissionStatus status = await _permissions.requestLocation();
    if (!status.isGranted) {
      return LocationCaptureResult.failure(
        status.isPermanentlyDenied
            ? 'Permissão de localização negada. Ative nas configurações do app.'
            : 'Permissão de localização negada. O ponto não foi capturado.',
        canOpenSettings: status.isPermanentlyDenied,
      );
    }

    // A notificação é necessária para o foreground service, mas a falha nela
    // não impede a leitura do GPS.
    try {
      await _permissions.requestNotification();
    } catch (_) {
      // Intencionalmente ignorado: em versões antigas a permissão não existe.
    }

    final int startedAt = DateTime.now().millisecondsSinceEpoch;
    try {
      await _adapter.configure(
        const BackgroundLocationConfig(
          intervalMinutes: 1,
          accuracy: LocationAccuracy.high,
          notificationTitle: 'GeoField',
          notificationBody: 'Capturando a localização do levantamento.',
        ),
      );
      await _adapter.initialize();
      await _adapter.startTracking();

      final LocationRecord? record = await _waitForFreshFix(startedAt);
      if (record == null) {
        return LocationCaptureResult.failure(
          'Não foi possível obter o sinal de GPS. Fique em local aberto e tente '
          'novamente.',
        );
      }

      return LocationCaptureResult.success(
        GpsFix(
          latitude: record.latitude,
          longitude: record.longitude,
          accuracy: record.accuracy,
          capturedAt: DateTime.fromMillisecondsSinceEpoch(
            record.timestamp,
            isUtc: true,
          ),
          provider: record.provider,
        ),
      );
    } on MissingPluginException catch (_) {
      return LocationCaptureResult.failure(
        'Captura automática indisponível neste dispositivo. Use o mapa ou a '
        'entrada manual.',
      );
    } catch (_) {
      return LocationCaptureResult.failure(
        'Não foi possível capturar a localização. Tente novamente.',
      );
    } finally {
      // Não deixa o serviço ligado: a captura é pontual, por botão.
      try {
        await _adapter.stopTracking();
      } catch (_) {
        // O serviço pode já ter sido encerrado pelo sistema.
      }
    }
  }

  @override
  Future<bool> openSettings() => _permissions.openSettings();

  /// O plugin ordena por timestamp DESC; ainda assim filtramos para garantir
  /// que nenhum registro antigo seja usado como posição atual.
  Future<LocationRecord?> _waitForFreshFix(int since) async {
    final DateTime deadline = DateTime.now().add(_timeout);
    while (true) {
      final List<LocationRecord> records =
          await _adapter.getLocations(sinceTimestamp: since);
      for (final LocationRecord record in records) {
        if (record.timestamp >= since) return record;
      }
      if (!DateTime.now().isBefore(deadline)) return null;
      await Future<void>.delayed(_pollInterval);
    }
  }
}
