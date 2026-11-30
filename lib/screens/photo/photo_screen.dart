import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/repositories/photo_repository.dart';
import '../../data/repositories/survey_repository.dart';
import '../../models/photo.dart';
import '../../models/survey.dart';
import '../../services/auth_service.dart';
import '../../services/photo_capture.dart';

// Tokens de DESIGN.md; valores que só existem no print 6 estão marcados
// no ponto de uso.
const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorBorder = Color(0xFFE2E7E2);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorOnPrimary = Color(0xFFFFFFFF);

/// Tela única de fotos do app (prints 5 e 6), agora com câmera real e
/// persistência local. `CameraScreen` foi removida; esta é a tela usada pela
/// Home, por Medir terreno e pelos detalhes do levantamento.
///
/// As fotos ficam apenas no dispositivo: o Drift guarda o caminho do arquivo.
/// Não há upload para Supabase Storage.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen({
    super.key,
    this.surveyId,
    this.photoRepository,
    this.surveyRepository,
    this.photoCapture,
  });

  /// Id do levantamento ao qual as fotos serão vinculadas.
  final String? surveyId;

  /// Repositório injetável para testes. Na aplicação, usa o banco local.
  final PhotoRepository? photoRepository;

  /// Repositório de levantamentos injetável para testes.
  final SurveyRepository? surveyRepository;

  /// Captura injetável para testes. Na aplicação, usa `image_picker`.
  final PhotoCapture? photoCapture;

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late final PhotoRepository _photoRepository;
  late final PhotoCapture _photoCapture;
  late final Stream<List<Photo>> _photosStream;
  bool _isSaving = false;

  // Texto neutro quando a tela é aberta sem levantamento vinculado.
  String _surveySubtitle = 'Nenhum levantamento selecionado';

  @override
  void initState() {
    super.initState();
    _photoRepository =
        widget.photoRepository ?? PhotoRepository(appDatabase, authService: AuthService());
    _photoCapture = widget.photoCapture ?? DevicePhotoCapture();
    final String? id = widget.surveyId;
    // Três StreamBuilder escutam o mesmo stream (preview, miniaturas e
    // rodapé): broadcast é obrigatório para evitar listeners duplicados.
    _photosStream = (id == null
            ? const Stream<List<Photo>>.empty()
            : _photoRepository.watchPhotosBySurvey(id))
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

  Future<void> _takePhoto() async {
    final String? surveyId = widget.surveyId;
    if (surveyId == null) {
      _showMessage(
        'Nenhum levantamento selecionado. Crie um levantamento primeiro.',
      );
      return;
    }
    if (_isSaving) return;

    setState(() => _isSaving = true);
    try {
      final String? imagePath = await _photoCapture.captureAndSave(
        surveyId: surveyId,
      );
      if (imagePath == null) return; // usuário cancelou
      await _photoRepository.addPhoto(
        surveyId: surveyId,
        imagePath: imagePath,
      );
    } catch (_) {
      _showMessage('Não foi possível tirar a foto. Tente novamente.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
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

  String _formatTime(DateTime date) {
    final DateTime local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  void _showAllPhotos(List<Photo> photos) {
    if (photos.isEmpty) {
      _showMessage('Nenhuma foto registrada neste levantamento.');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: _colorBackground,
          title: const Text(
            'Fotos do levantamento',
            style: TextStyle(
              color: _colorText,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: photos.length,
              itemBuilder: (context, index) {
                final Photo photo = photos[index];
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _PhotoImage(photo: photo),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Fechar'),
            ),
          ],
        );
      },
    );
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
                // 16 px de margem lateral vem do print 6.
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    _PhotoHeader(subtitle: _surveySubtitle),
                    const SizedBox(height: 24),
                    const Text(
                      'Fotografar terreno',
                      style: TextStyle(
                        color: _colorText,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Registre evidências visuais do levantamento.',
                      style: TextStyle(
                        color: _colorSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        height: 20 / 14,
                      ),
                    ),
                    const SizedBox(height: 16),
                    StreamBuilder<List<Photo>>(
                      stream: _photosStream,
                      builder: (context, snapshot) {
                        final List<Photo> photos =
                            snapshot.data ?? const <Photo>[];
                        return _PreviewCard(photo: photos.isEmpty ? null : photos.first);
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Fotos ficam apenas neste dispositivo.',
                      style: TextStyle(
                        color: _colorSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Fotos recentes',
                      style: TextStyle(
                        color: _colorText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<List<Photo>>(
                      stream: _photosStream,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Text(
                            'Não foi possível carregar as fotos.',
                            style: TextStyle(
                              color: _colorSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          );
                        }
                        final List<Photo> photos =
                            snapshot.data ?? const <Photo>[];
                        if (photos.isEmpty) {
                          return const _EmptyPhotos();
                        }
                        return _Thumbnails(
                          photos: photos.take(3).toList(growable: false),
                          timeLabel: _formatTime,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            StreamBuilder<List<Photo>>(
              stream: _photosStream,
              builder: (context, snapshot) {
                final List<Photo> photos = snapshot.data ?? const <Photo>[];
                return _PhotoFooter(
                  onAction: _isSaving ? null : _takePhoto,
                  onShowAll: () => _showAllPhotos(photos),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoHeader extends StatelessWidget {
  const _PhotoHeader({required this.subtitle});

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
                'Fotografar',
                style: TextStyle(
                  color: _colorText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 4),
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

class _PhotoImage extends StatelessWidget {
  const _PhotoImage({required this.photo});

  final Photo photo;

  @override
  Widget build(BuildContext context) {
    final File file = File(photo.imagePath);
    if (!file.existsSync()) {
      return const ColoredBox(
        color: _colorCard,
        child: Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: _colorSecondary,
            size: 28,
          ),
        ),
      );
    }
    return Image.file(
      file,
      fit: BoxFit.cover,
      // O arquivo pode ter sido removido fora do app desde a última leitura.
      errorBuilder: (_, _, _) => const ColoredBox(
        color: _colorCard,
        child: Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: _colorSecondary,
            size: 28,
          ),
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.photo});

  final Photo? photo;

  @override
  Widget build(BuildContext context) {
    return Container(
      // Proporção e ícone vêm do print 6; DESIGN.md não define placeholder.
      height: 220,
      decoration: BoxDecoration(
        color: _colorCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _colorBorder, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: photo == null
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.photo_camera_outlined,
                    color: _colorSecondary,
                    size: 48,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Pré-visualização da foto',
                    style: TextStyle(
                      color: _colorSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      height: 20 / 14,
                    ),
                  ),
                ],
              ),
            )
          : _PhotoImage(photo: photo!),
    );
  }
}

class _EmptyPhotos extends StatelessWidget {
  const _EmptyPhotos();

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
        'Nenhuma foto registrada neste levantamento.',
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

class _Thumbnails extends StatelessWidget {
  const _Thumbnails({
    required this.photos,
    required this.timeLabel,
  });

  final List<Photo> photos;
  final String Function(DateTime) timeLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (int index = 0; index < photos.length; index++) ...[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 80,
                  decoration: BoxDecoration(
                    color: _colorCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _colorBorder, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _PhotoImage(photo: photos[index]),
                ),
                const SizedBox(height: 6),
                Text(
                  'Foto ${index + 1}',
                  style: const TextStyle(
                    color: _colorText,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  timeLabel(photos[index].capturedAt),
                  style: const TextStyle(
                    color: _colorSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          if (index != photos.length - 1) const SizedBox(width: 12),
        ],
      ],
    );
  }
}

class _PhotoFooter extends StatelessWidget {
  const _PhotoFooter({
    required this.onAction,
    required this.onShowAll,
  });

  final VoidCallback? onAction;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(color: _colorBackground),
      child: Column(
        children: [
          // 56 px e raio 28 vêm do print. Hover/focus não definidos; disabled
          // usa a opacidade padrão do Material 3 enquanto a foto é salva.
          FilledButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.photo_camera, size: 18),
            label: const Text('Tirar foto'),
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
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: onShowAll,
              icon: const Icon(Icons.grid_view, color: _colorPrimary, size: 18),
              label: const Text(
                'Ver todas as fotos',
                style: TextStyle(
                  color: _colorPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: _colorPrimary,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
