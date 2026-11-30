import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:geofield/models/note.dart';
import 'package:geofield/models/photo.dart';
import 'package:geofield/models/point.dart';
import 'package:geofield/models/survey.dart';
import 'package:geofield/services/export_service.dart';

Survey _survey({String name = 'Terreno, Piedade'}) {
  return Survey(
    id: 'lev-1',
    userId: null,
    name: name,
    description: null,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
    deleted: false,
    status: SurveyStatus.finished,
  );
}

SurveyPoint _point(double lat, double lng) {
  return SurveyPoint(
    id: 'p-$lat',
    userId: null,
    surveyId: 'lev-1',
    latitude: lat,
    longitude: lng,
    accuracy: null,
    source: 'manual',
    capturedAt: DateTime.utc(2026, 1, 1, 14),
    createdAt: DateTime.utc(2026, 1, 1, 14),
    updatedAt: DateTime.utc(2026, 1, 1, 14),
    deleted: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // O Drift abre o banco no construtor do serviço e usa o path_provider.
  // Em testes de widget o Flutter já fornece o canal, mas aqui o serviço é
  // criado fora de pumpWidget: registramos o handler explicitamente.
  late final ExportService service;
  setUpAll(() async {
    final Directory temp = await Directory.systemTemp.createTemp(
      'geofield-export-test',
    );
    TestDefaultBinaryMessengerBinding
        .instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async {
        switch (call.method) {
          case 'getTemporaryDirectory':
          case 'getApplicationDocumentsDirectory':
          case 'getApplicationSupportDirectory':
          case 'getDownloadsDirectory':
            return temp.path;
          default:
            return null;
        }
      },
    );
    service = ExportService();
  });

  group('exportação CSV', () {
    test('escapa aspas, vírgulas e quebras de linha', () {
      expect(ExportService.escapeCell('Terreno, Piedade'), '"Terreno, Piedade"');
      expect(ExportService.escapeCell('disser "marco"'), '"disser ""marco"""');
      expect(ExportService.escapeCell('linha\nnova'), '"linha\nnova"');
      expect(ExportService.escapeCell('simples'), 'simples');
    });

    test('cabeçalho inclui BOM e todas as colunas', () {
      final String csv = service.buildCsv(const <SurveyExportData>[]);
      final List<String> lines = csv.split('\n');

      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(lines.first, contains('levantamento_id'));
      expect(lines.first, contains('aviso_precisao_gps'));
      expect(lines.first.split(','), hasLength(ExportService.columns.length));
    });

    test('gera uma linha por ponto com decimais em ponto e aviso obrigatório',
        () {
      final String csv = service.buildCsv(<SurveyExportData>[
        SurveyExportData(
          survey: _survey(),
          points: <SurveyPoint>[_point(-8.1874, -34.9221)],
          notes: const <Note>[],
          photos: const <Photo>[],
        ),
      ]);
      final List<String> lines = csv.trim().split('\n');

      expect(lines, hasLength(2));
      expect(lines[1], contains('"Terreno, Piedade"'));
      expect(lines[1], contains('-8.187400'));
      expect(lines[1], contains('-34.922100'));
      expect(lines[1], contains('P01'));
      expect(lines[1], contains('finished'));
      expect(lines[1], contains(kGpsAccuracyNotice));
    });

    test('inclui anotações e fotos agregadas com escape', () {
      final String csv = service.buildCsv(<SurveyExportData>[
        SurveyExportData(
          survey: _survey(name: 'Levantamento', ),
          points: const <SurveyPoint>[],
          notes: <Note>[
            Note(
              id: 'n1',
              userId: null,
              surveyId: 'lev-1',
              title: 'Acesso, lateral',
              body: 'Verificar medida',
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
              deleted: false,
            ),
          ],
          photos: <Photo>[
            Photo(
              id: 'f1',
              userId: null,
              surveyId: 'lev-1',
              imagePath: r'C:\fotos\foto-1.jpg',
              capturedAt: DateTime.utc(2026, 1, 1),
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
              deleted: false,
            ),
          ],
        ),
      ]);

      expect(csv, contains('Acesso, lateral: Verificar medida'));
      expect(csv, contains('foto-1.jpg'));
      // Caminho absoluto não é exportado, apenas o nome do arquivo.
      expect(csv, isNot(contains(r'C:\fotos')));
    });
  });
}
