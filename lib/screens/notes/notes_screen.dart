import 'dart:async';

import '../../data/app_database.dart';
import '../../data/repositories/note_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/note.dart';
import '../../models/survey.dart';
import '../../services/auth_service.dart';
import 'package:material_ui/material_ui.dart';

// Tokens de DESIGN.md; valores que só existem no print 4 estão marcados
// no ponto de uso.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorBorder = Color(0xFFE2E7E2);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorOnPrimary = Color(0xFFFFFFFF);

/// Tela "Registrar anotações" do print 4, agora com persistência real no Drift.
///
/// As anotações são filtradas por `surveyId` e exibidas com `StreamBuilder`.
/// Sem levantamento vinculado, a tela exibe um aviso e não salva nada.
class NotesScreen extends StatefulWidget {
  const NotesScreen({
    super.key,
    this.surveyId,
    this.noteRepository,
    this.surveyRepository,
  });

  /// Id do levantamento ao qual as anotações serão vinculadas.
  final String? surveyId;

  /// Repositório injetável para testes. Na aplicação, usa o banco local.
  final NoteRepository? noteRepository;

  /// Repositório de levantamentos injetável para testes.
  final SurveyRepository? surveyRepository;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final TextEditingController _controller = TextEditingController();
  late final NoteRepository _noteRepository;
  late final Stream<List<Note>> _notesStream;
  StreamSubscription<List<Survey>>? _surveySubscription;

  String _surveySubtitle = 'Nenhum levantamento selecionado';

  @override
  void initState() {
    super.initState();
    _noteRepository =
        widget.noteRepository ?? NoteRepository(appDatabase, authService: AuthService());
    final String? id = widget.surveyId;
    // Dois StreamBuilder escutam o mesmo stream (lista e rodapé), então ele
    // precisa ser broadcast; caso contrário o segundo listener lança
    // "Bad state: Stream has already been listened to".
    _notesStream = (id == null
            ? const Stream<List<Note>>.empty()
            : _noteRepository.watchNotesBySurvey(id))
        .asBroadcastStream();
    if (id != null) _loadSurveyName(id);
  }

  Future<void> _loadSurveyName(String id) async {
    final SurveyRepository repository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    final Survey? survey = await repository.getSurveyById(id);
    if (!mounted || survey == null) return;
    setState(() => _surveySubtitle = survey.name);
  }

  @override
  void dispose() {
    _surveySubscription?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _addNote() async {
    final String? surveyId = widget.surveyId;
    if (surveyId == null) {
      _showMessage('Nenhum levantamento selecionado. Crie um levantamento primeiro.');
      return;
    }
    final String text = _controller.text.trim();
    if (text.isEmpty) {
      _showMessage('Descreva a anotação antes de adicionar.');
      return;
    }

    await _noteRepository.addNote(
      surveyId: surveyId,
      title: 'Anotação',
      body: text,
    );
    _controller.clear();
  }

  Future<void> _deleteNote(Note note) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: _colorBackground,
          title: const Text(
            'Excluir anotação?',
            style: TextStyle(
              color: _colorText,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: const Text(
            'A anotação será marcada como excluída e não aparecerá mais na lista.',
            style: TextStyle(
              color: _colorSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 20 / 14,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Excluir'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await _noteRepository.softDeleteNote(note.id);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: _colorOnPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            height: 20 / 14,
          ),
        ),
        backgroundColor: _colorText,
      ),
    );
  }

  String _formatTime(DateTime date) {
    final DateTime local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                // 16 px de margem lateral vem do print 4.
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    _NotesHeader(subtitle: _surveySubtitle),
                    const SizedBox(height: 24),
                    const Text(
                      'Anotações do campo',
                      style: TextStyle(
                        color: _colorText,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Registre observações vinculadas ao levantamento.',
                      style: TextStyle(
                        color: _colorSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        height: 20 / 14,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _NewNoteCard(controller: _controller),
                    const SizedBox(height: 32),
                    StreamBuilder<List<Note>>(
                      stream: _notesStream,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Text(
                            'Não foi possível carregar as anotações.',
                            style: TextStyle(
                              color: _colorSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          );
                        }
                        final List<Note> notes = snapshot.data ?? const <Note>[];
                        if (notes.isEmpty) {
                          return const _EmptyNotes();
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final Note note in notes) ...[
                              _NoteCard(
                                note: note,
                                timeLabel: _formatTime(note.createdAt),
                                onDelete: () => _deleteNote(note),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            StreamBuilder<List<Note>>(
              stream: _notesStream,
              builder: (context, snapshot) {
                final int count = snapshot.data?.length ?? 0;
                return _NotesFooter(count: count, onAdd: _addNote);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NotesHeader extends StatelessWidget {
  const _NotesHeader({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_left, color: _colorText, size: 24),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Registrar anotações',
                style: TextStyle(
                  color: _colorText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  color: _colorSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NewNoteCard extends StatelessWidget {
  const _NewNoteCard({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Nova anotação',
            style: TextStyle(
              color: _colorText,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            maxLines: 5,
            style: const TextStyle(
              color: _colorText,
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 20 / 14,
            ),
            decoration: const InputDecoration(
              hintText:
                  'Descreva uma ocorrência, medida ou observação importante do local...',
              hintStyle: TextStyle(
                color: _colorSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w400,
                height: 20 / 14,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNotes extends StatelessWidget {
  const _EmptyNotes();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: const Text(
        'Nenhuma anotação registrada neste levantamento.',
        style: TextStyle(
          color: _colorSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w400,
          height: 20 / 13,
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.timeLabel,
    required this.onDelete,
  });

  final Note note;
  final String timeLabel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note.title,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
                const SizedBox(height: 8),
                // 13 px vem do print; DESIGN.md não registra 13 px regular.
                Text(
                  note.body,
                  style: const TextStyle(
                    color: _colorSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                timeLabel,
                style: const TextStyle(
                  color: _colorSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 4),
              IconButton(
                onPressed: onDelete,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                icon: const Icon(
                  Icons.delete_outline,
                  color: _colorSecondary,
                  size: 18,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NotesFooter extends StatelessWidget {
  const _NotesFooter({required this.count, required this.onAdd});

  final int count;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(color: _colorBackground),
      child: Column(
        children: [
          // Hover/focus não definidos no Figma; disabled usaria a opacidade
          // padrão do Material 3 se onPressed fosse null.
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nova anotação'),
            style: FilledButton.styleFrom(
              backgroundColor: _colorPrimary,
              foregroundColor: _colorOnPrimary,
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '$count anotações salvas',
            style: const TextStyle(
              color: _colorSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
