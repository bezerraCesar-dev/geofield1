import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/note_repository.dart';
import 'package:geofield/models/note.dart';
import 'package:geofield/screens/notes/notes_screen.dart';

class _FakeNoteRepository extends NoteRepository {
  _FakeNoteRepository() : super(appDatabase);

  final List<Note> notes = <Note>[];
  final List<String> deletedIds = <String>[];
  final StreamController<List<Note>> _controller =
      StreamController<List<Note>>.broadcast();
  String? _watchedSurveyId;

  void _emit() {
    if (_controller.isClosed) return;
    final String? id = _watchedSurveyId;
    _controller.add(
      id == null
          ? const <Note>[]
          : notes
              .where(
                (note) =>
                    note.surveyId == id && !deletedIds.contains(note.id),
              )
              .toList(),
    );
  }

  @override
  Stream<List<Note>> watchNotesBySurvey(String surveyId) {
    _watchedSurveyId = surveyId;
    // Broadcast + microtask garante que lista e rodapé recebam o mesmo
    // snapshot, inclusive após inclusão ou exclusão lógica.
    scheduleMicrotask(_emit);
    return _controller.stream;
  }

  @override
  Future<Note> addNote({
    required String surveyId,
    required String title,
    required String body,
  }) async {
    final Note note = Note(
      id: 'n${notes.length + 1}',
      userId: null,
      surveyId: surveyId,
      title: title,
      body: body,
      createdAt: DateTime.utc(2026, 1, 1, 14, 32),
      updatedAt: DateTime.utc(2026, 1, 1, 14, 32),
      deleted: false,
    );
    notes.add(note);
    _emit();
    return note;
  }

  @override
  Future<void> softDeleteNote(String id) async {
    deletedIds.add(id);
    _emit();
  }
}

void main() {
  testWidgets('anotação digitada é salva no repositório do levantamento',
      (tester) async {
    final _FakeNoteRepository repository = _FakeNoteRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: NotesScreen(surveyId: 'lev-1', noteRepository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Nenhuma anotação registrada neste levantamento.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byType(TextField),
      'Marco encontrado no limite norte',
    );
    await tester.tap(find.text('Nova anotação').last);
    await tester.pumpAndSettle();

    expect(repository.notes, hasLength(1));
    expect(repository.notes.single.surveyId, 'lev-1');
    expect(repository.notes.single.body, 'Marco encontrado no limite norte');
    expect(find.text('Marco encontrado no limite norte'), findsOneWidget);
    expect(find.text('1 anotações salvas'), findsOneWidget);
  });

  testWidgets('exclusão de anotação é lógica e pede confirmação',
      (tester) async {
    final _FakeNoteRepository repository = _FakeNoteRepository();
    await repository.addNote(
      surveyId: 'lev-1',
      title: 'Anotação',
      body: 'Texto que será excluído',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotesScreen(surveyId: 'lev-1', noteRepository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Texto que será excluído'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Excluir anotação?'), findsOneWidget);

    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect(repository.deletedIds, <String>['n1']);
    expect(repository.notes, hasLength(1)); // linha permanece no banco
    expect(find.text('Texto que será excluído'), findsNothing);
  });

  testWidgets('sem levantamento, salvar apenas avisa', (tester) async {
    final _FakeNoteRepository repository = _FakeNoteRepository();

    await tester.pumpWidget(
      MaterialApp(home: NotesScreen(noteRepository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Texto sem levantamento');
    await tester.tap(find.text('Nova anotação').last);
    await tester.pump();

    expect(
      find.text(
        'Nenhum levantamento selecionado. Crie um levantamento primeiro.',
      ),
      findsOneWidget,
    );
    expect(repository.notes, isEmpty);
  });
}
