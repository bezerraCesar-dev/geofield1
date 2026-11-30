import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/note_repository.dart';
import '../../data/repositories/point_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../services/auth_service.dart';

// Tokens de DESIGN.md. #EDF1EA e o raio 20 vêm do padrão de cards do print 2;
// valores ausentes no DESIGN.md são marcados no ponto de uso.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorBorder = Color(0xFFE2E7E2);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorOnPrimary = Color(0xFFFFFFFF);

/// Abstração mínima para tornar o logout testável sem Supabase.
abstract class ProfileAuth {
  String? get name;
  String? get email;
  Future<void> signOut();
}

/// Implementação padrão: lê o usuário atual e chama `AuthService.signOut()`.
class AuthServiceProfileAuth implements ProfileAuth {
  AuthServiceProfileAuth(this._authService);

  final AuthService _authService;

  @override
  String? get name {
    final Object? nome = _authService.currentUser?.userMetadata?['nome'];
    if (nome is String && nome.trim().isNotEmpty) return nome.trim();
    return null;
  }

  @override
  String? get email {
    final String? email = _authService.currentUser?.email;
    return (email == null || email.isEmpty) ? null : email;
  }

  @override
  Future<void> signOut() => _authService.signOut();
}

/// Resumo simples usado pelo Perfil.
class ProfileCounts {
  const ProfileCounts({
    required this.surveys,
    required this.points,
    required this.notes,
  });

  final int surveys;
  final int points;
  final int notes;
}

/// Aba Perfil: nome, e-mail, resumo local e botão de sair.
/// Nenhum dado fictício é exibido; quando não há usuário, textos são neutros.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.profileAuth,
    this.surveyRepository,
    this.pointRepository,
    this.noteRepository,
    this.onSignedOut,
  });

  /// Autenticação injetável para testes. Por padrão usa `AuthService`.
  final ProfileAuth? profileAuth;

  /// Repositórios injetáveis para testes de contagem.
  final SurveyRepository? surveyRepository;
  final PointRepository? pointRepository;
  final NoteRepository? noteRepository;

  /// Callback opcional chamado após o logout, para testes e integrações que
  /// não assinam o stream de autenticação do `AuthGate`.
  final VoidCallback? onSignedOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  AuthService? _ownedAuthService;
  late final ProfileAuth _profileAuth;
  late final SurveyRepository _surveyRepository;
  late final PointRepository _pointRepository;
  late final NoteRepository _noteRepository;

  ProfileCounts _counts = const ProfileCounts(surveys: 0, points: 0, notes: 0);
  bool _isSigningOut = false;

  @override
  void initState() {
    super.initState();
    final ProfileAuth? injected = widget.profileAuth;
    if (injected == null) {
      _ownedAuthService = AuthService();
      _profileAuth = AuthServiceProfileAuth(_ownedAuthService!);
    } else {
      _profileAuth = injected;
    }
    _surveyRepository =
        widget.surveyRepository ?? SurveyRepository(appDatabase);
    _pointRepository = widget.pointRepository ?? PointRepository(appDatabase);
    _noteRepository = widget.noteRepository ?? NoteRepository(appDatabase);
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    try {
      final int surveys = await _surveyRepository.countAllSurveys();
      final int points = await _pointRepository.countAllPoints();
      final int notes = await _noteRepository.countAllNotes();
      if (!mounted) return;
      setState(
        () => _counts = ProfileCounts(
          surveys: surveys,
          points: points,
          notes: notes,
        ),
      );
    } catch (_) {
      // Sem banco disponível, o resumo permanece em zero. Nenhum dado é inventado.
    }
  }

  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    try {
      await _profileAuth.signOut();
      widget.onSignedOut?.call();
    } catch (error) {
      final String message = error is AuthFailure
          ? error.message
          : 'Não foi possível sair. Tente novamente.';
      _showMessage(message);
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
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

  @override
  void dispose() {
    _ownedAuthService?.dispose();
    super.dispose();
  }

  String get _displayName {
    final String? name = _profileAuth.name;
    if (name != null && name.isNotEmpty) return name;
    final String? email = _profileAuth.email;
    if (email != null && email.isNotEmpty) return email;
    return 'Usuário';
  }

  String get _initial => _displayName.substring(0, 1).toUpperCase();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              const Text(
                'Perfil',
                style: TextStyle(
                  color: _colorText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              _IdentityCard(
                initial: _initial,
                name: _displayName,
                email: _profileAuth.email ?? 'E-mail não informado',
              ),
              const SizedBox(height: 24),
              const Text(
                'Resumo do app',
                style: TextStyle(
                  color: _colorText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              _SummaryGrid(counts: _counts),
              const SizedBox(height: 24),
              // Hover/focus não definidos no Figma; disabled usa a opacidade
              // padrão do Material 3 durante o logout.
              FilledButton.icon(
                onPressed: _isSigningOut ? null : _signOut,
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('Sair'),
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
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.initial,
    required this.name,
    required this.email,
  });

  final String initial;
  final String name;
  final String email;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: _colorPrimary,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: const TextStyle(
                color: _colorOnPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  email,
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
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({required this.counts});

  final ProfileCounts counts;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SummaryTile(
            label: 'Levantamentos',
            value: counts.surveys,
            icon: Icons.list_alt,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _SummaryTile(
            label: 'Pontos',
            value: counts.points,
            icon: Icons.location_on,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _SummaryTile(
            label: 'Anotações',
            value: counts.notes,
            icon: Icons.edit_note,
          ),
        ),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final int value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _colorPrimary, size: 18),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: const TextStyle(
              color: _colorText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: _colorSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
