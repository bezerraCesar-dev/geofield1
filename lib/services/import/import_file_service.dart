import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'coordinate_file_parser.dart';

/// Arquivo escolhido pelo usuário, ainda sem cópia durável.
class SelectedImportFile {
  const SelectedImportFile({
    required this.name,
    required this.extension,
    required this.size,
    this.path,
    this.bytes,
  });

  final String name;
  final String extension;
  final int size;
  final String? path;
  final Uint8List? bytes;
}

class ImportFileException implements Exception {
  const ImportFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Abstração para testes: a UI não fala diretamente com `file_picker`.
abstract class ImportFilePicker {
  const ImportFilePicker();

  Future<SelectedImportFile?> pickFile();
}

class DeviceImportFilePicker extends ImportFilePicker {
  const DeviceImportFilePicker();

  @override
  Future<SelectedImportFile?> pickFile() async {
    final PlatformFile? file = await FilePicker.pickFile(
      dialogTitle: 'Selecionar arquivo de coordenadas',
      type: FileType.custom,
      allowedExtensions: CoordinateFileParser.supportedExtensions,
    );
    if (file == null) return null;
    return SelectedImportFile(
      name: file.name,
      extension: (file.extension ?? '').toLowerCase(),
      size: await file.length() ?? file.lengthSync() ?? 0,
      path: file.path,
    );
  }
}

/// Abstração da cópia durável do arquivo original.
abstract class ImportFileStore {
  const ImportFileStore();

  /// Copia o arquivo para `geofield-imports/<batchId>/` e devolve o caminho
  /// relativo, que é o único gravado no banco e no lote.
  Future<String> copyOriginal({
    required String batchId,
    required SelectedImportFile file,
  });

  Future<Uint8List> readBytes(SelectedImportFile file);
}

class DeviceImportFileStore extends ImportFileStore {
  const DeviceImportFileStore();

  @override
  Future<String> copyOriginal({
    required String batchId,
    required SelectedImportFile file,
  }) async {
    final Directory documents = await getApplicationDocumentsDirectory();
    final Directory target = Directory(
      '${documents.path}${Platform.pathSeparator}geofield-imports'
      '${Platform.pathSeparator}$batchId',
    );
    await target.create(recursive: true);
    final String relativeName = 'original.${file.extension}';
    final File destination = File(
      '${target.path}${Platform.pathSeparator}$relativeName',
    );
    if (file.bytes != null) {
      await destination.writeAsBytes(file.bytes!, flush: true);
    } else {
      if (file.path == null) {
        throw const ImportFileException(
          'O arquivo selecionado não pode ser copiado para o dispositivo.',
        );
      }
      await File(file.path!).copy(destination.path);
    }
    return relativeName;
  }

  @override
  Future<Uint8List> readBytes(SelectedImportFile file) async {
    if (file.bytes != null) return file.bytes!;
    if (file.path == null) {
      throw const ImportFileException('Não foi possível ler o arquivo.');
    }
    return File(file.path!).readAsBytes();
  }
}

/// Validações feitas antes de qualquer processamento pesado.
class ImportFileService {
  ImportFileService({ImportFileStore? store})
      : _store = store ?? const DeviceImportFileStore();

  static const int maxFileBytes = 10 * 1024 * 1024;

  final ImportFileStore _store;

  void validate(SelectedImportFile file) {
    if (!CoordinateFileParser.supportedExtensions.contains(file.extension)) {
      throw ImportFileException(
        'Formato não suportado. Use ${CoordinateFileParser.supportedExtensions.join(', ')}.',
      );
    }
    if (file.size <= 0) {
      throw const ImportFileException('O arquivo está vazio.');
    }
    if (file.size > maxFileBytes) {
      throw const ImportFileException(
        'Arquivo maior que 10 MB. Escolha um arquivo menor.',
      );
    }
  }

  Future<Uint8List> readBytes(SelectedImportFile file) => _store.readBytes(file);

  Future<String> copyOriginal({
    required String batchId,
    required SelectedImportFile file,
  }) =>
      _store.copyOriginal(batchId: batchId, file: file);
}
