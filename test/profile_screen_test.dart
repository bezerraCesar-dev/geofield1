import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:geofield/data/app_database.dart';
import 'package:geofield/data/repositories/note_repository.dart';
import 'package:geofield/data/repositories/point_repository.dart';
import 'package:geofield/data/repositories/survey_repository.dart';
import 'package:geofield/screens/profile/profile_screen.dart';
import 'package:geofield/services/auth_service.dart';

class _FakeProfileAuth implements ProfileAuth {
  _FakeProfileAuth({
    this.name = 'Ana',
    this.email = 'ana@exemplo.com',
    this.shouldFail = false,
  });

  @override
  final String? name;
  @override
  final String? email;
  final bool shouldFail;
  int signOutCalls = 0;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (shouldFail) throw const AuthFailure('Não foi possível sair.');
  }
}

class _FakeSurveyRepository extends SurveyRepository {
  _FakeSurveyRepository() : super(appDatabase);

  @override
  Future<int> countAllSurveys() async => 2;
}

class _FakePointRepository extends PointRepository {
  _FakePointRepository() : super(appDatabase);

  @override
  Future<int> countAllPoints() async => 7;
}

class _FakeNoteRepository extends NoteRepository {
  _FakeNoteRepository() : super(appDatabase);

  @override
  Future<int> countAllNotes() async => 3;
}

Future<void> _pumpProfile(
  WidgetTester tester,
  _FakeProfileAuth auth, {
  VoidCallback? onSignedOut,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ProfileScreen(
        profileAuth: auth,
        surveyRepository: _FakeSurveyRepository(),
        pointRepository: _FakePointRepository(),
        noteRepository: _FakeNoteRepository(),
        onSignedOut: onSignedOut,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Perfil mostra nome, e-mail e resumo real do banco local',
      (tester) async {
    await _pumpProfile(
      tester,
      _FakeProfileAuth(name: 'Ana', email: 'ana@exemplo.com'),
    );

    expect(find.text('Perfil'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('ana@exemplo.com'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Levantamentos'), findsOneWidget);
    expect(find.text('Pontos'), findsOneWidget);
    expect(find.text('Anotações'), findsOneWidget);
    expect(find.text('Sair'), findsOneWidget);
  });

  testWidgets('botão Sair chama AuthService via abstração e avisa a app',
      (tester) async {
    final _FakeProfileAuth auth = _FakeProfileAuth(
      name: 'Ana',
      email: 'ana@exemplo.com',
    );
    int signedOutCalls = 0;
    await _pumpProfile(
      tester,
      auth,
      onSignedOut: () => signedOutCalls++,
    );

    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();

    expect(auth.signOutCalls, 1);
    expect(signedOutCalls, 1);
  });

  testWidgets('falha no logout exibe mensagem em pt-BR', (tester) async {
    await _pumpProfile(
      tester,
      _FakeProfileAuth(shouldFail: true),
    );

    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();

    expect(find.text('Não foi possível sair.'), findsOneWidget);
  });
}
