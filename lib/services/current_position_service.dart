import 'package:geolocator/geolocator.dart';

import 'gps_capture_service.dart';

/// Resultado de uma leitura pontual: posição real do [geolocator] ou uma
/// mensagem em pt-BR explicando por que não foi possível ler.
class CurrentPositionResult {
  const CurrentPositionResult._({
    this.position,
    this.message,
    this.canOpenSettings = false,
  });

  factory CurrentPositionResult.success(Position position) =>
      CurrentPositionResult._(position: position);

  factory CurrentPositionResult.failure(
    String message, {
    bool canOpenSettings = false,
  }) =>
      CurrentPositionResult._(
        message: message,
        canOpenSettings: canOpenSettings,
      );

  final Position? position;
  final String? message;
  final bool canOpenSettings;

  bool get isSuccess => position != null;
}

/// Leitura pontual da posição do dispositivo.
///
/// Usada tanto para centralizar o mapa ao abrir "Medir terreno" quanto para
/// gravar o ponto quando o usuário toca em "+ Coletar ponto".
abstract class CurrentPositionService {
  const CurrentPositionService();

  Future<CurrentPositionResult> readCurrentPosition();

  Future<bool> openSettings();

  /// Stream contínua usada pelo modo de caminhamento.
  ///
  /// A implementação real verifica serviço/permissão antes de escutar e já
  /// aplica `distanceFilter: 5` para descartar ruído do GPS.
  Stream<Position> getPositionStream();
}

/// Implementação real sobre `geolocator`.
///
/// Segue a ordem exigida pelo fluxo do app: serviço de localização ativo,
/// `checkPermission`, `requestPermission` quando necessário e somente então
/// `getCurrentPosition` com `LocationAccuracy.high`. Nenhuma posição antiga é
/// reaproveitada.
class GeolocatorCurrentPositionService implements CurrentPositionService {
  GeolocatorCurrentPositionService({GeolocatorPlatform? platform})
      : _platform = platform ?? GeolocatorPlatform.instance;

  final GeolocatorPlatform _platform;

  @override
  Future<CurrentPositionResult> readCurrentPosition() async {
    try {
      final bool serviceEnabled = await _platform.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return CurrentPositionResult.failure(
          'Localização desativada. Ative o GPS do dispositivo e tente novamente.',
          canOpenSettings: true,
        );
      }

      LocationPermission permission = await _platform.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await _platform.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return CurrentPositionResult.failure(
          permission == LocationPermission.deniedForever
              ? 'Permissão de localização negada. Ative nas configurações do app.'
              : 'Permissão de localização negada. O ponto não foi capturado.',
          canOpenSettings: permission == LocationPermission.deniedForever,
        );
      }

      if (permission == LocationPermission.unableToDetermine) {
        return CurrentPositionResult.failure(
          'Não foi possível determinar a permissão de localização. '
          'Verifique as configurações do app.',
          canOpenSettings: true,
        );
      }

      // geolocator 14 usa `locationSettings`; `desiredAccuracy` foi removido.
      final Position position = await _platform.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );

      return CurrentPositionResult.success(position);
    } on LocationServiceDisabledException catch (_) {
      return CurrentPositionResult.failure(
        'Localização desativada. Ative o GPS do dispositivo e tente novamente.',
        canOpenSettings: true,
      );
    } on PermissionDeniedException catch (_) {
      return CurrentPositionResult.failure(
        'Permissão de localização negada. Ative nas configurações do app.',
        canOpenSettings: true,
      );
    } catch (_) {
      return CurrentPositionResult.failure(
        'Não foi possível capturar a localização. Tente novamente.',
      );
    }
  }

  @override
  Stream<Position> getPositionStream() async* {
    final bool serviceEnabled = await _platform.isLocationServiceEnabled();
    if (!serviceEnabled) throw const LocationServiceDisabledException();

    LocationPermission permission = await _platform.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await _platform.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      throw PermissionDeniedException(
        'Permissão de localização negada.',
      );
    }

    yield* _platform.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    );
  }

  @override
  Future<bool> openSettings() => _platform.openAppSettings();
}

/// Permite que códigos/testes antigos continuem injetando [LocationCapture].
class LegacyLocationCapturePositionService implements CurrentPositionService {
  const LegacyLocationCapturePositionService(this._capture);

  final LocationCapture _capture;

  @override
  Future<CurrentPositionResult> readCurrentPosition() async {
    final LocationCaptureResult result =
        await _capture.captureCurrentPosition();
    final GpsFix? fix = result.fix;
    if (fix == null) {
      return CurrentPositionResult.failure(
        result.message ?? 'Não foi possível capturar a localização.',
        canOpenSettings: result.canOpenSettings,
      );
    }
    return CurrentPositionResult.success(_positionFromFix(fix));
  }

  @override
  Stream<Position> getPositionStream() =>
      throw UnsupportedError(
        'Caminhamento indisponível no serviço legado de localização.',
      );

  @override
  Future<bool> openSettings() => _capture.openSettings();

  /// O contrato legado devolve `GpsFix`; convertemos para `Position` para que a
  /// tela mantenha um único tipo de estado (`Position?`).
  Position _positionFromFix(GpsFix fix) {
    return Position(
      latitude: fix.latitude,
      longitude: fix.longitude,
      timestamp: fix.capturedAt,
      accuracy: fix.accuracy ?? 0,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
      hasAccuracy: fix.accuracy != null,
    );
  }
}
