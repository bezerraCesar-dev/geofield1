import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/photo_repository.dart';
import 'package:geofield/models/photo.dart';
import 'package:geofield/screens/photo/photo_screen.dart';
import 'package:geofield/services/photo_capture.dart';

// PNG 1x1 transparente: usado para que Image.file decodifique nas miniaturas.
final List<int> _pngBytes = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

class _FakePhotoCapture extends PhotoCapture {
  const _FakePhotoCapture(this.path);

  final String path;

  @override
  Future<String?> captureAndSave({required String surveyId}) async => path;
}

class _FakePhotoRepository extends PhotoRepository {
  _FakePhotoRepository(this.photos) : super(appDatabase);

  final List<Photo> photos;
  int addCount = 0;
  final StreamController<List<Photo>> _controller =
      StreamController<List<Photo>>.broadcast();
  String? _watchedSurveyId;

  void _emit() {
    if (_controller.isClosed) return;
    final String? id = _watchedSurveyId;
    _controller.add(
      id == null
          ? const <Photo>[]
          : photos.where((photo) => photo.surveyId == id).toList(),
    );
  }

  @override
  Stream<List<Photo>> watchPhotosBySurvey(String surveyId) {
    _watchedSurveyId = surveyId;
    // Broadcast + microtask garante que os três StreamBuilder recebam o mesmo
    // snapshot, inclusive após uma inclusão.
    scheduleMicrotask(_emit);
    return _controller.stream;
  }

  @override
  Future<Photo> addPhoto({
    required String surveyId,
    required String imagePath,
    DateTime? capturedAt,
  }) async {
    addCount++;
    final Photo created = Photo(
      id: 'nova-$addCount',
      userId: null,
      surveyId: surveyId,
      imagePath: imagePath,
      capturedAt: DateTime.utc(2026, 1, 1),
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      deleted: false,
    );
    photos.add(created);
    _emit();
    return created;
  }
}

Photo _photo(String id, String path) {
  return Photo(
    id: id,
    userId: null,
    surveyId: 'lev-1',
    imagePath: path,
    capturedAt: DateTime.utc(2026, 1, 1, 14, 5),
    createdAt: DateTime.utc(2026, 1, 1, 14, 5),
    updatedAt: DateTime.utc(2026, 1, 1, 14, 5),
    deleted: false,
  );
}

void main() {
  late String imagePath;

  setUp(() async {
    final Directory temp = await Directory.systemTemp.createTemp('geofield-test');
    imagePath = '${temp.path}${Platform.pathSeparator}foto.png';
    await File(imagePath).writeAsBytes(_pngBytes);
  });

  testWidgets('sem fotos, mostra preview vazio e aviso de armazenamento local',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          surveyId: 'lev-1',
          photoRepository: _FakePhotoRepository(<Photo>[]),
          photoCapture: _FakePhotoCapture(imagePath),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fotografar'), findsOneWidget);
    expect(find.text('Fotografar terreno'), findsOneWidget);
    expect(
      find.text('Registre evidências visuais do levantamento.'),
      findsOneWidget,
    );
    expect(find.text('Pré-visualização da foto'), findsOneWidget);
    expect(find.text('Fotos recentes'), findsOneWidget);
    expect(
      find.text('Nenhuma foto registrada neste levantamento.'),
      findsOneWidget,
    );
    expect(find.text('Fotos ficam apenas neste dispositivo.'), findsOneWidget);
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Ver todas as fotos'), findsOneWidget);
  });

  testWidgets('com fotos salvas, exibe miniatura real filtrada por surveyId',
      (tester) async {
    final _FakePhotoRepository repository = _FakePhotoRepository(<Photo>[
      _photo('f1', imagePath),
      _photo('f2', imagePath),
      Photo(
        id: 'f3',
        userId: null,
        surveyId: 'outro',
        imagePath: imagePath,
        capturedAt: DateTime.utc(2026, 1, 1),
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
        deleted: false,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          surveyId: 'lev-1',
          photoRepository: repository,
          photoCapture: _FakePhotoCapture(imagePath),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pré-visualização da foto'), findsNothing);
    expect(find.text('Foto 1'), findsOneWidget);
    expect(find.text('Foto 2'), findsOneWidget);
    expect(find.text('Foto 3'), findsNothing);
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('Tirar foto captura e registra o caminho no repositório',
      (tester) async {
    final _FakePhotoRepository repository =
        _FakePhotoRepository(<Photo>[]);

    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          surveyId: 'lev-1',
          photoRepository: repository,
          photoCapture: _FakePhotoCapture(imagePath),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tirar foto'));
    await tester.pumpAndSettle();

    expect(repository.addCount, 1);
    expect(repository.photos.single.imagePath, imagePath);
    expect(find.text('Foto 1'), findsOneWidget);
  });

  testWidgets('sem levantamento, Tirar foto avisa e não captura', (tester) async {
    final _FakePhotoRepository repository =
        _FakePhotoRepository(<Photo>[]);

    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          photoRepository: repository,
          photoCapture: _FakePhotoCapture(imagePath),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tirar foto'));
    await tester.pump();

    expect(
      find.text(
        'Nenhum levantamento selecionado. Crie um levantamento primeiro.',
      ),
      findsOneWidget,
    );
    expect(repository.addCount, 0);
  });

  testWidgets('Ver todas as fotos abre a galeria local', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          surveyId: 'lev-1',
          photoRepository: _FakePhotoRepository(<Photo>[
            _photo('f1', imagePath),
          ]),
          photoCapture: _FakePhotoCapture(imagePath),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ver todas as fotos'));
    await tester.pumpAndSettle();

    expect(find.text('Fotos do levantamento'), findsOneWidget);
    expect(find.text('Fechar'), findsOneWidget);
  });
}
