import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Abstração da câmera para que a tela de fotos seja testável sem abrir a
/// câmera do dispositivo (o mesmo padrão de injeção usado nos repositórios).
abstract class PhotoCapture {
  const PhotoCapture();

  /// Tira uma foto e copia o arquivo para o diretório privado do levantamento.
  ///
  /// Retorna `null` quando o usuário cancela. Fotos ficam apenas no
  /// dispositivo; nada é enviado ao Supabase Storage.
  Future<String?> captureAndSave({required String surveyId});
}

/// Implementação real com `image_picker` + `path_provider`.
class DevicePhotoCapture extends PhotoCapture {
  DevicePhotoCapture({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> captureAndSave({required String surveyId}) async {
    final XFile? image = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (image == null) return null;

    final Directory documents = await getApplicationDocumentsDirectory();
    final Directory target = Directory(
      '${documents.path}${Platform.pathSeparator}geofield-photos'
      '${Platform.pathSeparator}$surveyId',
    );
    await target.create(recursive: true);

    final String fileName =
        'foto-${DateTime.now().microsecondsSinceEpoch}.jpg';
    final File saved = await File(image.path).copy(
      '${target.path}${Platform.pathSeparator}$fileName',
    );
    return saved.path;
  }
}
