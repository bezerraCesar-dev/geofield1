import 'dart:io';
import 'dart:ui' as ui;

import 'package:share_plus/share_plus.dart';

/// Resultado da interação com o compartilhamento nativo.
///
/// `shared` significa que o usuário escolheu uma ação na folha de
/// compartilhamento; não garante que o aplicativo destino concluiu o envio.
enum CsvShareOutcome {
  shared,
  dismissed,
  unavailable,
}

/// Abstração para permitir testes da tela sem abrir a folha nativa.
abstract class CsvShareService {
  const CsvShareService();

  Future<CsvShareOutcome> shareCsv(
    File file, {
    String? subject,
    ui.Rect? sharePositionOrigin,
  });
}

/// Usa a folha de compartilhamento do sistema (`ACTION_SEND` no Android e
/// `UIActivityViewController` no iOS) para escolher o aplicativo destino.
class SharePlusCsvShareService extends CsvShareService {
  const SharePlusCsvShareService();

  @override
  Future<CsvShareOutcome> shareCsv(
    File file, {
    String? subject,
    ui.Rect? sharePositionOrigin,
  }) async {
    final ShareResult result = await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path)],
        subject: subject,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );

    return switch (result.status) {
      ShareResultStatus.success => CsvShareOutcome.shared,
      ShareResultStatus.dismissed => CsvShareOutcome.dismissed,
      ShareResultStatus.unavailable => CsvShareOutcome.unavailable,
    };
  }
}
