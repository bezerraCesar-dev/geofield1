import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../models/import/import_field.dart';
import '../../models/import/import_issue.dart';
import '../../models/import/import_preview.dart';
import '../../models/import/import_settings.dart';
import '../../services/import/coordinate_file_parser.dart';
import '../../services/import/crs_catalog.dart';
import '../../services/import/import_file_service.dart';
import '../../services/import/import_service.dart';

const Color _colorBackground = Color(0xFFF7F7F2);
const Color _colorCard = Color(0xFFEDF1EA);
const Color _colorPrimary = Color(0xFF18583D);
const Color _colorText = Color(0xFF1F2723);
const Color _colorSecondary = Color(0xFF68716C);
const Color _colorOnPrimary = Color(0xFFFFFFFF);

enum ImportStep {
  file,
  interpretation,
  mapping,
  crs,
  preview,
  result,
}

extension _ImportStepInfo on ImportStep {
  String get label => switch (this) {
        ImportStep.file => '1. Arquivo',
        ImportStep.interpretation => '2. Interpretação',
        ImportStep.mapping => '3. Colunas',
        ImportStep.crs => '4. CRS',
        ImportStep.preview => '5. Revisão',
        ImportStep.result => '6. Resultado',
      };
}

/// Fluxo guiado de importação de coordenadas medidas por equipamento
/// profissional. Nenhuma gravação acontece antes da confirmação final.
class ImportCoordinatesScreen extends StatefulWidget {
  const ImportCoordinatesScreen({
    super.key,
    required this.surveyId,
    required this.surveyName,
    this.filePicker,
    this.fileService,
    this.importService,
  });

  final String surveyId;
  final String surveyName;
  final ImportFilePicker? filePicker;
  final ImportFileService? fileService;
  final ImportService? importService;

  @override
  State<ImportCoordinatesScreen> createState() =>
      _ImportCoordinatesScreenState();
}

class _ImportCoordinatesScreenState extends State<ImportCoordinatesScreen> {
  late final ImportFilePicker _filePicker;
  late final ImportFileService _fileService;
  late final ImportService _importService;

  ImportStep _step = ImportStep.file;
  SelectedImportFile? _file;
  ImportDetection? _detection;
  ImportAnalysis? _analysis;
  ImportResult? _result;
  ImportSettings _settings = _defaultSettings();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _filePicker = widget.filePicker ?? const DeviceImportFilePicker();
    _fileService = widget.fileService ?? ImportFileService();
    _importService = widget.importService ?? ImportService(database: appDatabase);
  }

  static ImportSettings _defaultSettings() => ImportSettings(
        delimiter: ',',
        hasHeader: true,
        encoding: 'utf8',
        decimalSeparator: '.',
        coordinateOrder: CoordinateOrder.latLon,
        crsCode: CrsCatalog.wgs84Geographic.code,
        unit: 'degree',
        useSequenceColumn: false,
        columnMapping: const <ImportField, int>{},
      );

  bool get _canAdvance {
    final ImportAnalysis? analysis = _analysis;
    if (analysis == null) return false;
    switch (_step) {
      case ImportStep.file:
        return _file != null;
      case ImportStep.interpretation:
        return !analysis.preview.hasBlockingGlobalIssue;
      case ImportStep.mapping:
        return !analysis.preview.hasBlockingGlobalIssue;
      case ImportStep.crs:
        return !analysis.preview.hasBlockingGlobalIssue;
      case ImportStep.preview:
        return analysis.preview.importedCount > 0 &&
            !analysis.preview.hasBlockingGlobalIssue;
      case ImportStep.result:
        return false;
    }
  }

  List<String> get _columnLabels {
    final ImportAnalysis? analysis = _analysis;
    if (analysis == null) return const <String>[];
    if (analysis.parsed.headers.isNotEmpty) return analysis.parsed.headers;
    final int count = analysis.parsed.rows.isEmpty
        ? 0
        : analysis.parsed.rows.first.cells.length;
    return List<String>.generate(
      count,
      (int index) => 'Coluna ${index + 1}',
      growable: false,
    );
  }

  Future<void> _pickFile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final SelectedImportFile? picked = await _filePicker.pickFile();
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      _fileService.validate(picked);
      if (!mounted) return;
      setState(() {
        _file = picked;
        _settings = _defaultSettings();
      });
      await _analyze();
      final ImportDetection? detected = _detection;
      if (detected != null && mounted) {
        // Primeiro aplica a detecção e relê o arquivo; só depois sugere colunas.
        // Sugerir mapeamento usando a leitura com o delimitador padrão faria
        // um arquivo ';' ou TAB parecer ter uma única coluna.
        setState(() {
          _settings = _settings.copyWith(
            delimiter: detected.delimiter,
            hasHeader: detected.hasHeader,
            encoding: detected.encoding,
            decimalSeparator: detected.decimalSeparator,
          );
        });
        await _analyze();
        if (!mounted) return;
        final Map<ImportField, int> mapping = CoordinateFileParser.suggestMapping(
          _analysis?.parsed.headers ?? const <String>[],
        );
        setState(() {
          _settings = _settings.copyWith(columnMapping: mapping);
        });
        await _analyze();
      }
      if (mounted) {
        setState(() {
          _step = ImportStep.interpretation;
          _busy = false;
        });
      }
    } on ImportFileException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Não foi possível ler o arquivo selecionado.';
          _busy = false;
        });
      }
    }
  }

  Future<void> _updateSettings(ImportSettings next) async {
    setState(() {
      _settings = next;
      _busy = true;
      _error = null;
    });
    await _analyze();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _analyze() async {
    final SelectedImportFile? file = _file;
    if (file == null) return;
    try {
      final ImportAnalysis analysis = await _importService.analyze(
        file: file,
        settings: _settings,
      );
      if (!mounted) return;
      setState(() {
        _analysis = analysis;
        _detection = analysis.detection;
      });
    } on ImportFileException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Não foi possível interpretar o arquivo.');
    }
  }

  void _setMapping(ImportField field, int? index) {
    final Map<ImportField, int> mapping = Map<ImportField, int>.from(
      _settings.columnMapping,
    );
    if (index == null) {
      mapping.remove(field);
    } else {
      mapping[field] = index;
    }
    unawaited(_updateSettings(_settings.copyWith(columnMapping: mapping)));
  }

  void _setCrs(String crsCode) {
    final CrsInfo info = CrsCatalog.find(crsCode) ?? CrsCatalog.wgs84Geographic;
    unawaited(
      _updateSettings(
        _settings.copyWith(
          crsCode: info.code,
          coordinateOrder: info.isProjected
              ? CoordinateOrder.eastNorth
              : CoordinateOrder.latLon,
          unit: info.isProjected ? 'meter' : 'degree',
          datum: info.datum,
          utmZone: info.utmZone,
          hemisphere: info.isProjected ? info.hemisphere : null,
          clearUtmZone: !info.isProjected,
          clearHemisphere: !info.isProjected,
        ),
      ),
    );
  }

  void _toggleExcluded(int sourceRow, bool excluded) {
    final ImportAnalysis? analysis = _analysis;
    if (analysis == null) return;
    setState(() {
      _analysis = ImportAnalysis(
        detection: analysis.detection,
        parsed: analysis.parsed,
        bytes: analysis.bytes,
        preview: analysis.preview.withRowExcluded(sourceRow, excluded),
      );
    });
  }

  Future<void> _confirmImport() async {
    final SelectedImportFile? file = _file;
    final ImportPreview? preview = _analysis?.preview;
    if (file == null || preview == null || !_canAdvance) return;

    final bool confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Confirmar importação'),
            content: Text(
              'Serão adicionados ${preview.importedCount} pontos ao levantamento '
              '"${widget.surveyName}". Os pontos existentes serão preservados.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Confirmar'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ImportResult result = await _importService.commit(
        surveyId: widget.surveyId,
        file: file,
        preview: preview,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _step = ImportStep.result;
        _busy = false;
      });
    } on ImportFileException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Não foi possível gravar a importação. Nada foi alterado.';
          _busy = false;
        });
      }
    }
  }

  void _goBack() {
    if (_busy) return;
    if (_step == ImportStep.interpretation) {
      setState(() => _step = ImportStep.file);
      return;
    }
    if (_step == ImportStep.mapping) {
      setState(() => _step = ImportStep.interpretation);
      return;
    }
    if (_step == ImportStep.crs) {
      setState(() => _step = ImportStep.mapping);
      return;
    }
    if (_step == ImportStep.preview) {
      setState(() => _step = ImportStep.crs);
    }
  }

  void _next() {
    if (!_canAdvance) return;
    setState(() {
      switch (_step) {
        case ImportStep.file:
          _step = ImportStep.interpretation;
        case ImportStep.interpretation:
          _step = ImportStep.mapping;
        case ImportStep.mapping:
          _step = ImportStep.crs;
        case ImportStep.crs:
          _step = ImportStep.preview;
        case ImportStep.preview:
        case ImportStep.result:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorBackground,
      appBar: AppBar(
        title: const Text('Importar coordenadas'),
        backgroundColor: _colorPrimary,
        foregroundColor: _colorOnPrimary,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _StepHeader(step: _step, surveyName: widget.surveyName),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB3261E), fontSize: 14),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildStep(),
              ),
            ),
            _buildActions(),
          ],
        ),
      ),
    );
  }

  Widget _buildStep() {
    switch (_step) {
      case ImportStep.file:
        return _FileStep(
          file: _file,
          onPick: _busy ? null : _pickFile,
        );
      case ImportStep.interpretation:
        return _InterpretationStep(
          settings: _settings,
          detection: _detection,
          onChanged: _busy ? null : _updateSettings,
        );
      case ImportStep.mapping:
        return _MappingStep(
          labels: _columnLabels,
          mapping: _settings.columnMapping,
          onChanged: _busy ? null : _setMapping,
        );
      case ImportStep.crs:
        return _CrsStep(
          settings: _settings,
          onChanged: _busy ? null : _updateSettings,
          onCrsChanged: _busy ? null : _setCrs,
        );
      case ImportStep.preview:
        final ImportAnalysis analysis = _analysis!;
        return _PreviewStep(
          preview: analysis.preview,
          onToggleExcluded: _toggleExcluded,
        );
      case ImportStep.result:
        return _ResultStep(result: _result!);
    }
  }

  Widget _buildActions() {
    if (_step == ImportStep.result) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_result),
            icon: const Icon(Icons.check),
            label: const Text('Voltar ao levantamento'),
            style: FilledButton.styleFrom(
              backgroundColor: _colorPrimary,
              foregroundColor: _colorOnPrimary,
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(color: _colorBackground),
      child: Row(
        children: <Widget>[
          if (_step != ImportStep.file)
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton(
                  // Hover/focus não definidos no Figma; apenas o estado normal.
                  // Se houvesse disabled, seria a opacidade padrão do Material 3.
                  onPressed: _busy ? null : _goBack,
                  child: const Text('Voltar'),
                ),
              ),
            ),
          if (_step != ImportStep.file) const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton(
                // Botões desabilitados usam a opacidade padrão do Material 3.
                onPressed: _busy || !_canAdvance
                    ? null
                    : (_step == ImportStep.preview ? _confirmImport : _next),
                style: FilledButton.styleFrom(
                  backgroundColor: _colorPrimary,
                  foregroundColor: _colorOnPrimary,
                  minimumSize: const Size.fromHeight(56),
                ),
                child: Text(
                  _step == ImportStep.preview
                      ? 'Confirmar importação'
                      : 'Continuar',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step, required this.surveyName});

  final ImportStep step;
  final String surveyName;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      color: _colorCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            step.label,
            style: const TextStyle(
              color: _colorPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Levantamento: $surveyName',
            style: const TextStyle(
              color: _colorSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _FileStep extends StatelessWidget {
  const _FileStep({required this.file, required this.onPick});

  final SelectedImportFile? file;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Card(
          color: _colorCard,
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Use a exportação da estação total ou do GNSS profissional. '
              'O GeoField organiza e visualiza esses pontos; ele não substitui '
              'o equipamento e não aumenta a precisão das medições.',
              style: TextStyle(
                color: _colorText,
                fontSize: 14,
                height: 20 / 14,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          file == null
              ? 'Nenhum arquivo selecionado'
              : 'Arquivo: ${file!.name} (${(file!.size / 1024).toStringAsFixed(1)} KB)',
          style: const TextStyle(color: _colorText, fontSize: 14),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.upload_file),
            label: const Text('Selecionar arquivo CSV/TXT'),
            style: FilledButton.styleFrom(
              backgroundColor: _colorPrimary,
              foregroundColor: _colorOnPrimary,
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Formatos: CSV, TXT e ASC. Limite: 10 MB. O arquivo original fica '
          'apenas no dispositivo e não é enviado ao Supabase.',
          style: TextStyle(color: _colorSecondary, fontSize: 12, height: 18 / 12),
        ),
      ],
    );
  }
}

class _InterpretationStep extends StatelessWidget {
  const _InterpretationStep({
    required this.settings,
    required this.detection,
    required this.onChanged,
  });

  final ImportSettings settings;
  final ImportDetection? detection;
  final ValueChanged<ImportSettings>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _HelpText(
          'Confirme como o arquivo foi escrito. A detecção automática é apenas '
          'uma sugestão e nada é interpretado sem sua confirmação.',
        ),
        _Dropdown<String>(
          label: 'Delimitador',
          value: settings.delimiter,
          items: <String>[',', ';', '\t', '|'],
          itemLabel: (String value) => switch (value) {
            '\t' => 'TAB',
            _ => value,
          },
          onChanged: onChanged == null
              ? null
              : (String value) => onChanged!(settings.copyWith(delimiter: value)),
        ),
        _SwitchRow(
          label: 'A primeira linha é cabeçalho',
          value: settings.hasHeader,
          onChanged: onChanged == null
              ? null
              : (bool value) => onChanged!(settings.copyWith(hasHeader: value)),
        ),
        _Dropdown<String>(
          label: 'Codificação',
          value: settings.encoding,
          items: const <String>['utf8', 'latin1'],
          itemLabel: (String value) => value == 'utf8' ? 'UTF-8' : 'Latin-1',
          onChanged: onChanged == null
              ? null
              : (String value) => onChanged!(settings.copyWith(encoding: value)),
        ),
        _Dropdown<String>(
          label: 'Separador decimal',
          value: settings.decimalSeparator,
          items: const <String>['.', ','],
          itemLabel: (String value) => value == '.' ? 'Ponto (1.234)' : 'Vírgula (1,234)',
          onChanged: onChanged == null
              ? null
              : (String value) =>
                  onChanged!(settings.copyWith(decimalSeparator: value)),
        ),
        if (detection != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Detecção: delimitador ${detection!.delimiter == '\t' ? 'TAB' : detection!.delimiter}, '
            'decimal ${detection!.decimalSeparator}, '
            '${detection!.hasHeader ? 'com cabeçalho' : 'sem cabeçalho'}.',
            style: const TextStyle(color: _colorSecondary, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _MappingStep extends StatelessWidget {
  const _MappingStep({
    required this.labels,
    required this.mapping,
    required this.onChanged,
  });

  final List<String> labels;
  final Map<ImportField, int> mapping;
  final ValueChanged2? onChanged;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) {
      return const _HelpText('Não foi possível ler colunas deste arquivo.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _HelpText(
          'Associe cada informação à coluna correspondente. Campos opcionais '
          'podem ficar sem coluna; nenhum valor será inventado.',
        ),
        for (final ImportField field in ImportField.values)
          _Dropdown<int?>(
            label: field.label,
            value: mapping[field],
            items: <int?>[
              null,
              ...List<int>.generate(labels.length, (int index) => index),
            ],
            itemLabel: (int? value) =>
                value == null ? 'Não usar' : '${value + 1} · ${labels[value]}',
            onChanged: onChanged == null
                ? null
                : (int? value) => onChanged!(field, value),
          ),
      ],
    );
  }
}

typedef ValueChanged2 = void Function(ImportField field, int? index);

class _CrsStep extends StatelessWidget {
  const _CrsStep({
    required this.settings,
    required this.onChanged,
    required this.onCrsChanged,
  });

  final ImportSettings settings;
  final ValueChanged<ImportSettings>? onChanged;
  final ValueChanged<String>? onCrsChanged;

  @override
  Widget build(BuildContext context) {
    final CrsInfo? info = CrsCatalog.find(settings.crsCode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _HelpText(
          'Confirme o sistema de coordenadas e a ordem das colunas. O app não '
          'assume CRS, fuso, datum ou unidade sem sua confirmação.',
        ),
        _Dropdown<String>(
          label: 'Sistema de coordenadas (CRS)',
          value: info?.code ?? settings.crsCode,
          items: CrsCatalog.all.map((CrsInfo item) => item.code).toList(),
          itemLabel: (String value) =>
              CrsCatalog.find(value)?.label ?? value,
          onChanged: onCrsChanged,
        ),
        _Dropdown<CoordinateOrder>(
          label: 'Ordem das coordenadas',
          value: settings.coordinateOrder,
          items: CoordinateOrder.values,
          itemLabel: (CoordinateOrder value) => value.label,
          onChanged: onChanged == null
              ? null
              : (CoordinateOrder value) => onChanged!(
                    settings.copyWith(
                      coordinateOrder: value,
                      unit: value.isProjected ? 'meter' : 'degree',
                    ),
                  ),
        ),
        _Dropdown<String>(
          label: 'Unidade',
          value: settings.unit,
          items: const <String>['meter', 'degree', 'foot'],
          itemLabel: (String value) => switch (value) {
            'meter' => 'Metro',
            'degree' => 'Grau',
            _ => 'Pé (sem conversão automática)',
          },
          onChanged: onChanged == null
              ? null
              : (String value) => onChanged!(settings.copyWith(unit: value)),
        ),
        _SwitchRow(
          label: 'Usar coluna de sequência dos vértices',
          value: settings.useSequenceColumn,
          onChanged: onChanged == null
              ? null
              : (bool value) =>
                  onChanged!(settings.copyWith(useSequenceColumn: value)),
        ),
        const SizedBox(height: 8),
        Text(
          info == null
              ? 'CRS não suportado.'
              : 'Datum: ${info.datum} · '
                  '${info.utmZone == null ? 'sem fuso UTM' : 'fuso ${info.utmZone}${info.hemisphere}'} · '
                  'unidade: ${info.unit}.',
          style: const TextStyle(color: _colorSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        const Text(
          'Geographic means latitude/longitude. UTM uses easting/northing in '
          'meters. Coordenadas de GPS de smartphone não são topograficamente '
          'precisas; a precisão depende do dispositivo, do ambiente e do sinal GNSS.',
          style: TextStyle(color: _colorSecondary, fontSize: 12, height: 18 / 12),
        ),
      ],
    );
  }
}

class _PreviewStep extends StatelessWidget {
  const _PreviewStep({
    required this.preview,
    required this.onToggleExcluded,
  });

  final ImportPreview preview;
  final void Function(int sourceRow, bool excluded) onToggleExcluded;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SummaryCard(preview: preview),
        const SizedBox(height: 12),
        const _HelpText(
          'Revise as linhas antes de gravar. Desmarque uma linha para não '
          'importá-la; o arquivo original não é alterado e duplicados nunca '
          'são removidos automaticamente.',
        ),
        for (final ImportIssue issue in preview.globalIssues)
          _IssueTile(issue: issue),
        const SizedBox(height: 8),
        for (final InterpretedImportPoint row in preview.rows)
          Card(
            color: _colorCard,
            child: CheckboxListTile(
              value: !row.excluded,
              onChanged: (bool? checked) =>
                  onToggleExcluded(row.sourceRow, !(checked ?? false)),
              title: Text(
                'Linha ${row.sourceRow} · ${row.hasError ? 'Erro' : row.excluded ? 'Ignorada' : 'Pronta'}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Seq ${row.effectiveSequence} · '
                'origem ${_formatOriginal(row)} · '
                'WGS84 ${_formatConverted(row)}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }

  String _formatOriginal(InterpretedImportPoint row) {
    final double? x = row.originalEasting ?? row.originalLongitude;
    final double? y = row.originalNorthing ?? row.originalLatitude;
    if (x == null || y == null) return 'inválida';
    return '${x.toStringAsFixed(4)}, ${y.toStringAsFixed(4)}';
  }

  String _formatConverted(InterpretedImportPoint row) {
    if (row.latitude == null || row.longitude == null) return 'indisponível';
    return '${row.latitude!.toStringAsFixed(6)}, ${row.longitude!.toStringAsFixed(6)}';
  }
}

class _IssueTile extends StatelessWidget {
  const _IssueTile({required this.issue});

  final ImportIssue issue;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        '${issue.level.label}: ${issue.message}'
        '${issue.row == null ? '' : ' (linha ${issue.row})'}',
        style: TextStyle(
          color: issue.isError ? const Color(0xFFB3261E) : _colorSecondary,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.preview});

  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: _colorCard,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${preview.importedCount} pontos serão importados',
              style: const TextStyle(
                color: _colorText,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${preview.skippedCount} linhas ignoradas · '
              '${preview.warningCount} avisos · '
              'CRS ${preview.settings.crsCode}',
              style: const TextStyle(color: _colorSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultStep extends StatelessWidget {
  const _ResultStep({required this.result});

  final ImportResult result;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Card(
          color: _colorCard,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Importação concluída',
                  style: TextStyle(
                    color: _colorText,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${result.importedCount} pontos adicionados; '
                  '${result.skippedCount} ignorados; '
                  '${result.warningCount} avisos.',
                  style: const TextStyle(color: _colorText, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Text(
                  'Lote ${result.batchId}',
                  style: const TextStyle(color: _colorSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const _HelpText(
          'Os pontos importados estão disponíveis no mapa, nas anotações, nas '
          'fotos, nos cálculos e na exportação. O arquivo original permanece '
          'no dispositivo.',
        ),
      ],
    );
  }
}

class _HelpText extends StatelessWidget {
  const _HelpText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          color: _colorSecondary,
          fontSize: 13,
          height: 18 / 13,
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: Text(label, style: const TextStyle(fontSize: 14)),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> items;
  final String Function(T value) itemLabel;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          underline: const SizedBox.shrink(),
          items: <DropdownMenuItem<T>>[
            for (final T item in items)
              DropdownMenuItem<T>(
                value: item,
                child: Text(
                  itemLabel(item),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (T? value) {
                  if (value != null) onChanged!(value);
                },
        ),
      ),
    );
  }
}
