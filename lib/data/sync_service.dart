import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:syncable/syncable.dart';

import '../config/supabase_config.dart';
import '../data/app_database.dart';
import '../models/import_batch.dart';
import '../models/point.dart';
import '../models/survey.dart';
import '../services/auth_service.dart';

/// Coordena a sincronização local (Drift) <-> Supabase.
///
/// Usa o `syncable` para filas em tempo real e complementa com um pull inicial
/// ao autenticar, garantindo que dados remotos existentes cheguem ao dispositivo.
class SyncService {
  SyncService({
    required AppDatabase database,
    required this._authService,
    this._supabaseClient,
  }) : _db = database;

  static SyncService? instance;

  final AppDatabase _db;
  final AuthService _authService;
  final SupabaseClient? _supabaseClient;

  SyncManager<AppDatabase>? _manager;
  StreamSubscription<AuthStatus>? _authSub;
  bool _started = false;
  bool _pulling = false;

  SupabaseClient get _client => _supabaseClient ?? SupabaseConfig.client;

  bool get _canSync {
    if (_supabaseClient != null) return true;
    return SupabaseConfig.isReady;
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    instance ??= this;

    if (!_canSync) return;

    try {
      _manager = SyncManager<AppDatabase>(
        localDatabase: _db,
        supabaseClient: _client,
      );
      _manager!
        ..registerSyncable<Survey>(
          backendTable: 'surveys',
          fromJson: Survey.fromJson,
          companionConstructor: SurveysCompanion.new,
        )
        ..registerSyncable<SurveyPoint>(
          backendTable: 'points',
          fromJson: SurveyPoint.fromJson,
          companionConstructor: PointsCompanion.new,
        )
        ..registerSyncable<ImportBatch>(
          backendTable: 'import_batches',
          fromJson: ImportBatch.fromJson,
          companionConstructor: ImportBatchesCompanion.new,
        );

      await _applyAuthState(_authService.currentStatus);

      _authSub = _authService.onAuthStateChange.listen((status) {
        unawaited(_applyAuthState(status));
      });
    } catch (e) {
      debugPrint('SyncService.start falhou: $e');
    }
  }

  Future<void> _applyAuthState(AuthStatus status) async {
    final manager = _manager;
    if (manager == null || !_canSync) return;

    if (status == AuthStatus.authenticated) {
      final String? userId = _authService.currentUserId;
      if (userId == null || userId.isEmpty) return;

      try {
        manager.setUserId(userId);
        await manager.fillMissingUserIdForLocalTables();
        await _pullRemote();
        manager.enableSync();
      } catch (e) {
        debugPrint('SyncService auth sync falhou: $e');
      }
      return;
    }

    try {
      manager.disableSync();
      manager.setUserId('');
    } catch (e) {
      debugPrint('SyncService disable falhou: $e');
    }
  }

  /// Pull inicial/refresh: baixa dados remotos do usuário e aplica no Drift.
  /// Conflito: versão com `updated_at` mais recente vence.
  Future<void> _pullRemote() async {
    if (_pulling || !_canSync) return;
    final String? userId = _authService.currentUserId;
    if (userId == null || userId.isEmpty) return;

    _pulling = true;
    try {
      final surveysData = await _client
          .from('surveys')
          .select()
          .eq('user_id', userId);
      final pointsData = await _client
          .from('points')
          .select()
          .eq('user_id', userId);

      await _db.transaction(() async {
        final Map<String, Survey> surveysById = await _loadSurveysById();
        final Map<String, SurveyPoint> pointsById = await _loadPointsById();
        await upsertSurveys(
          List<Map<String, dynamic>>.from(surveysData),
          surveysById,
        );
        await upsertPoints(
          List<Map<String, dynamic>>.from(pointsData),
          pointsById,
        );
      });

      // A tabela de lotes só existe no Supabase depois que o SQL for aplicado
      // manualmente. A ausência dela não pode impedir o pull dos levantamentos.
      try {
        final batchesData = await _client
            .from('import_batches')
            .select()
            .eq('user_id', userId);
        await _db.transaction(() async {
          final Map<String, ImportBatch> batchesById = await _loadBatchesById();
          await upsertBatches(
            List<Map<String, dynamic>>.from(batchesData),
            batchesById,
          );
        });
      } catch (e) {
        debugPrint('SyncService.pullRemote lotes indisponíveis: $e');
      }
    } catch (e) {
      debugPrint('SyncService.pullRemote falhou: $e');
    } finally {
      _pulling = false;
    }
  }

  Future<Map<String, Survey>> _loadSurveysById() async {
    final List<Survey> rows = await _db.select(_db.surveys).get();
    return <String, Survey>{for (final Survey row in rows) row.id: row};
  }

  @visibleForTesting
  Future<void> upsertSurveys(
    List<Map<String, dynamic>> rows, [
    Map<String, Survey>? localById,
  ]) async {
    final Map<String, Survey> locals = localById ?? await _loadSurveysById();
    for (final Map<String, dynamic> row in rows) {
      final Survey remote = Survey.fromJson(row);
      final Survey? local = locals[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        await _db
            .into(_db.surveys)
            .insertOnConflictUpdate(remote.toCompanion());
        locals[remote.id] = remote;
      }
    }
  }

  Future<Map<String, SurveyPoint>> _loadPointsById() async {
    final List<SurveyPoint> rows = await _db.select(_db.points).get();
    return <String, SurveyPoint>{
      for (final SurveyPoint row in rows) row.id: row,
    };
  }

  @visibleForTesting
  Future<void> upsertPoints(
    List<Map<String, dynamic>> rows, [
    Map<String, SurveyPoint>? localById,
  ]) async {
    final Map<String, SurveyPoint> locals =
        localById ?? await _loadPointsById();
    for (final Map<String, dynamic> row in rows) {
      final SurveyPoint remote = SurveyPoint.fromJson(row);
      final SurveyPoint? local = locals[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        await _db.into(_db.points).insertOnConflictUpdate(remote.toCompanion());
        locals[remote.id] = remote;
      }
    }
  }

  Future<Map<String, ImportBatch>> _loadBatchesById() async {
    final List<ImportBatch> rows = await _db.select(_db.importBatches).get();
    return <String, ImportBatch>{
      for (final ImportBatch row in rows) row.id: row,
    };
  }

  @visibleForTesting
  Future<void> upsertBatches(
    List<Map<String, dynamic>> rows, [
    Map<String, ImportBatch>? localById,
  ]) async {
    final Map<String, ImportBatch> locals =
        localById ?? await _loadBatchesById();
    for (final Map<String, dynamic> row in rows) {
      final ImportBatch remote = ImportBatch.fromJson(row);
      final ImportBatch? local = locals[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        await _db
            .into(_db.importBatches)
            .insertOnConflictUpdate(remote.toCompanion());
        locals[remote.id] = remote;
      }
    }
  }

  /// Push direto (fallback/garantia) de um levantamento.
  Future<void> pushSurvey(Survey survey) async {
    if (!_canSync) return;
    final String? userId = _authService.currentUserId ?? survey.userId;
    if (userId == null) return;
    try {
      final data = survey.toJson()..['user_id'] = userId;
      await _client.from('surveys').upsert(data);
    } catch (e) {
      debugPrint('SyncService.pushSurvey falhou: $e');
    }
  }

  Future<void> pushPoint(SurveyPoint point) async {
    if (!_canSync) return;
    final String? userId = _authService.currentUserId ?? point.userId;
    if (userId == null) return;
    try {
      final data = point.toJson()..['user_id'] = userId;
      await _client.from('points').upsert(data);
    } catch (e) {
      debugPrint('SyncService.pushPoint falhou: $e');
    }
  }

  Future<void> pushBatch(ImportBatch batch) async {
    if (!_canSync) return;
    final String? userId = _authService.currentUserId ?? batch.userId;
    if (userId == null) return;
    try {
      final data = batch.toJson()..['user_id'] = userId;
      await _client.from('import_batches').upsert(data);
    } catch (e) {
      // O SQL manual ainda pode não ter criado a tabela; o lote fica local.
      debugPrint('SyncService.pushBatch falhou: $e');
    }
  }

  Future<void> dispose() async {
    await _authSub?.cancel();
    _manager?.dispose();
    if (identical(instance, this)) instance = null;
  }
}
