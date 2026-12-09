import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adguard_home_manager/models/server_status.dart';
import 'package:adguard_home_manager/models/filtering_status.dart';
import 'package:adguard_home_manager/constants/enums.dart';
import 'package:adguard_home_manager/providers/servers_provider.dart';
import 'package:adguard_home_manager/functions/time_server_disabled.dart';
import 'package:adguard_home_manager/services/host_rule_diagnostics.dart';
import 'package:adguard_home_manager/services/manual_rule_provenance_service.dart';
import 'package:adguard_home_manager/services/module_config_service.dart';

class RuleMutationUndoSnapshot {
  final List<String> previousRules;
  final String? committedRevision;
  final String domain;
  final String appliedStatus;

  const RuleMutationUndoSnapshot({
    required this.previousRules,
    required this.committedRevision,
    required this.domain,
    required this.appliedStatus,
  });
}

class BlockUnblockOutcome {
  final bool ok;
  final bool conflictDetected;
  final bool provenanceSaveFailed;
  final bool provenanceInterrupted;
  final bool provenanceLegacyUnconfirmed;
  final bool readbackFailed;
  final String? message;
  final RuleMutationUndoSnapshot? undoSnapshot;

  const BlockUnblockOutcome({
    required this.ok,
    this.conflictDetected = false,
    this.provenanceSaveFailed = false,
    this.provenanceInterrupted = false,
    this.provenanceLegacyUnconfirmed = false,
    this.readbackFailed = false,
    this.message,
    this.undoSnapshot,
  });
}

class StatusProvider with ChangeNotifier {
  final DateTime Function() _nowProvider;
  final Future<bool> Function()? _onExpiredRefreshOverride;
  final ManualRuleProvenanceService _provenanceService;

  StatusProvider({
    DateTime Function()? nowProvider,
    Future<bool> Function()? onExpiredRefreshOverride,
    ManualRuleProvenanceService? provenanceService,
  })  : _nowProvider = nowProvider ?? DateTime.now,
        _onExpiredRefreshOverride = onExpiredRefreshOverride,
        _provenanceService =
            provenanceService ?? ManualRuleProvenanceService.instance;

  ServersProvider? _serversProvider;

  void update(ServersProvider? provider) {
    _serversProvider = provider;
  }

  LoadStatus _loadStatus = LoadStatus.loading;
  ServerStatus? _serverStatus; // serverStatus != null means server is connected
  List<String> _protectionsManagementProcess =
      []; // protections that are currenty being enabled or disabled
  FilteringStatus? _filteringStatus;

  // Countdown
  DateTime? _currentDeadline;
  Timer? _countdown;
  int _remaining = 0;
  bool _disposed = false;
  bool _refreshingAfterCountdown = false;
  int? _lastBlockingStatusCode;
  final ValueNotifier<int> remainingTimeNotifier = ValueNotifier<int>(0);

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _countdown?.cancel();
    _countdown = null;
    _currentDeadline = null;
    remainingTimeNotifier.dispose();
    super.dispose();
  }

  LoadStatus get loadStatus {
    return _loadStatus;
  }

  ServerStatus? get serverStatus {
    return _serverStatus;
  }

  List<String> get protectionsManagementProcess {
    return _protectionsManagementProcess;
  }

  FilteringStatus? get filteringStatus {
    return _filteringStatus;
  }

  int? get lastBlockingStatusCode => _lastBlockingStatusCode;

  int get remainingTime {
    return _remaining;
  }

  DateTime? get currentDeadline {
    return _currentDeadline;
  }

  bool get hasActiveCountdown => _countdown != null && _countdown!.isActive;

  int _computeRemainingSeconds(DateTime deadline) {
    final diffMs = deadline.difference(_nowProvider()).inMilliseconds;
    if (diffMs <= 0) return 0;
    return (diffMs + 999) ~/ 1000;
  }

  void setServerStatusData({
    required ServerStatus data,
  }) {
    _serverStatus = data;
    final disabledUntil = data.disabledUntil;
    if (disabledUntil != null) {
      final remaining = _computeRemainingSeconds(disabledUntil);
      if (remaining > 0) {
        if (_countdown == null ||
            !_countdown!.isActive ||
            _currentDeadline != disabledUntil) {
          startCountdown(disabledUntil);
        }
      } else {
        stopCountdown();
      }
    } else {
      stopCountdown();
    }
    notifyListeners();
  }

  void setServerStatusLoad(LoadStatus status) {
    _loadStatus = status;
    notifyListeners();
  }

  void _triggerCountdownExpiredRefresh() {
    if (_disposed || _refreshingAfterCountdown) return;
    _refreshingAfterCountdown = true;
    notifyListeners();
    final override = _onExpiredRefreshOverride;
    if (override != null) {
      unawaited(
        override().whenComplete(() {
          _refreshingAfterCountdown = false;
        }),
      );
      return;
    }
    if (_serversProvider?.apiClient2 == null) {
      _refreshingAfterCountdown = false;
      return;
    }
    unawaited(
      getServerStatus().whenComplete(() {
        _refreshingAfterCountdown = false;
      }),
    );
  }

  void startCountdown(DateTime deadline) {
    stopCountdown();
    if (_disposed) return;

    final initialRemaining = _computeRemainingSeconds(deadline);
    if (initialRemaining <= 0) {
      _triggerCountdownExpiredRefresh();
      return;
    }

    _currentDeadline = deadline;
    _remaining = initialRemaining;
    remainingTimeNotifier.value = _remaining;

    _countdown = Timer.periodic(
      const Duration(seconds: 1),
      (Timer timer) {
        if (_disposed || _currentDeadline == null) {
          timer.cancel();
          _countdown = null;
          return;
        }
        final nextRemaining = _computeRemainingSeconds(_currentDeadline!);
        if (nextRemaining <= 0) {
          stopCountdown();
          _triggerCountdownExpiredRefresh();
        } else {
          _remaining = nextRemaining;
          remainingTimeNotifier.value = _remaining;
        }
      },
    );
  }

  void stopCountdown() {
    _countdown?.cancel();
    _countdown = null;
    _remaining = 0;
    _currentDeadline = null;
    if (!_disposed) {
      remainingTimeNotifier.value = 0;
    }
  }

  Future<bool> updateBlocking(
      {required String block, required bool newStatus, int? time}) async {
    _lastBlockingStatusCode = null;
    switch (block) {
      case 'general':
        _protectionsManagementProcess.add('general');
        notifyListeners();

        final result = await _serversProvider!.apiClient2!
            .updateGeneralProtection(enable: newStatus, time: time);

        _protectionsManagementProcess =
            _protectionsManagementProcess.where((e) => e != 'general').toList();

        if (result.successful == true) {
          _serverStatus!.generalEnabled = newStatus;
          if (time != null) {
            final deadline = generateTimeDeadline(time);
            _serverStatus!.timeGeneralDisabled = time;
            _serverStatus!.disabledUntil = deadline;
            startCountdown(deadline);
          } else {
            _serverStatus!.timeGeneralDisabled = 0;
            _serverStatus!.disabledUntil = null;
            stopCountdown();
          }
          // 切换总开关时自动刷新 AGH 缓存与系统 DNS 缓存，确保立即生效
          unawaited(_serversProvider!.apiClient2!.resetDnsCache());
          if (Platform.isAndroid) {
            unawaited(ModuleConfigService().flushSystemDnsCache());
          }
          notifyListeners();
          return true;
        } else {
          _lastBlockingStatusCode = result.statusCode;
          notifyListeners();
          return false;
        }

      case 'filtering':
        _protectionsManagementProcess.add('filtering');
        notifyListeners();

        final result = await _serversProvider!.apiClient2!.updateFiltering(
          enable: newStatus,
        );

        _protectionsManagementProcess = _protectionsManagementProcess
            .where((e) => e != 'filtering')
            .toList();

        if (result.successful == true) {
          _serverStatus!.filteringEnabled = newStatus;
          notifyListeners();
          return true;
        } else {
          _lastBlockingStatusCode = result.statusCode;
          notifyListeners();
          return false;
        }

      case 'safeBrowsing':
        _protectionsManagementProcess.add('safeBrowsing');
        notifyListeners();

        final result = await _serversProvider!.apiClient2!
            .updateSafeBrowsing(enable: newStatus);

        _protectionsManagementProcess = _protectionsManagementProcess
            .where((e) => e != 'safeBrowsing')
            .toList();

        if (result.successful == true) {
          _serverStatus!.safeBrowsingEnabled = newStatus;
          notifyListeners();
          return true;
        } else {
          return false;
        }

      case 'parentalControl':
        _protectionsManagementProcess.add('parentalControl');
        notifyListeners();

        final result = await _serversProvider!.apiClient2!
            .updateParentalControl(enable: newStatus);

        _protectionsManagementProcess = _protectionsManagementProcess
            .where((e) => e != 'parentalControl')
            .toList();

        if (result.successful == true) {
          _serverStatus!.parentalControlEnabled = newStatus;
          notifyListeners();
          return true;
        } else {
          return false;
        }

      default:
        return false;
    }
  }

  void setFilteringEnabledStatus(bool status) {
    _serverStatus!.filteringEnabled = status;
  }

  Future<bool> getFilteringRules() async {
    final result = await _serversProvider!.apiClient2!.getFilteringRules();
    if (result.successful == true) {
      _filteringStatus = result.content as FilteringStatus;
      notifyListeners();
      return true;
    } else {
      return false;
    }
  }

  Future<bool> getServerStatus({
    bool? withLoadingIndicator = true,
  }) async {
    if (withLoadingIndicator == true) {
      _loadStatus = LoadStatus.loading;
    }

    var result = await _serversProvider!.apiClient2!.getServerStatus();
    if (result.successful != true && Platform.isAndroid) {
      // 如果由于核心重启导致端口变化，自动重读 AdGuardHome.yaml 并同步端口
      final addr = await ModuleConfigService().readHttpAddress();
      if (addr != null && addr.isNotEmpty) {
        await _serversProvider!.autoConnectModule(addr);
        final selected = _serversProvider!.selectedServer;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('moduleHttpAddress', addr);
        if (selected != null && selected.port != null) {
          await prefs.setInt('adguard_port', selected.port!);
        }
        result = await _serversProvider!.apiClient2!.getServerStatus();
      }
    }

    if (result.successful == true) {
      final status = result.content as ServerStatus;
      setServerStatusData(data: status);
      _loadStatus = LoadStatus.loaded;
      notifyListeners();
      return true;
    } else {
      if (withLoadingIndicator == true) _loadStatus = LoadStatus.error;
      notifyListeners();
      return false;
    }
  }

  Future<BlockUnblockOutcome> blockUnblockDomainDetailed({
    required String domain,
    required String newStatus,
    String entryPoint = '日志详情',
  }) async {
    if (_serverStatus == null) {
      return const BlockUnblockOutcome(ok: false, message: '未加载服务器状态');
    }
    final api = _serversProvider?.apiClient2;
    if (api == null) {
      return const BlockUnblockOutcome(ok: false, message: '未连接服务器');
    }

    return ServerRuleWriteQueue.run(api.server, (session) async {
      final rules = await api.getFilteringRules();
      if (rules.successful != true || rules.content is! FilteringStatus) {
        return const BlockUnblockOutcome(
          ok: false,
          message: '读取当前自定义规则失败，未修改任何规则',
        );
      }

      FilteringStatus oldStatus = _serverStatus!.filteringStatus;
      final fetched = rules.content as FilteringStatus;
      final beforeRules = List<String>.from(fetched.userRules);

      final exactRules = {
        "||$domain^",
        "||$domain^\$important",
        "@@||$domain^",
        "@@||$domain^\$important",
      };
      List<String> newRules = beforeRules
          .where((d) => !exactRules.contains(d.trim()))
          .toList();
      if (newStatus == 'block') {
        newRules.add("||$domain^\$important");
      } else if (newStatus == 'unblock') {
        newRules.add("@@||$domain^\$important");
      }

      final result = await api.postFilteringRules(
        data: {
          'rules': newRules,
          if (fetched.userRulesRevision != null &&
              fetched.userRulesRevision!.isNotEmpty)
            'expected_revision': fetched.userRulesRevision,
        },
      );

      if (result.successful == true) {
        session.bumpLocalEpoch();

        // 写后回读最新规则状态并严格校验提交 revision 与列表全量一致，严禁用外部变更误记为本次手动操作
        final confirmRes = await api.getFilteringRules();
        bool provenanceSaveFailed = false;
        bool provenanceInterrupted = false;
        bool provenanceLegacyUnconfirmed = false;
        bool readbackFailed = false;
        String? outcomeMessage;
        RuleMutationUndoSnapshot? undoSnapshot;
        if (confirmRes.successful == true &&
            confirmRes.content is FilteringStatus) {
          final confirmed = confirmRes.content as FilteringStatus;
          _filteringStatus = confirmed;
          _serverStatus!.filteringStatus.userRules = confirmed.userRules;
          final provOut = await _provenanceService.applyCommitBoundDiff(
            serverKey: session.serverKey,
            rulesBeforeCommit: beforeRules,
            beforeRevision: fetched.userRulesRevision,
            rulesSubmitted: newRules,
            rulesReadback: confirmed.userRules,
            committedRevision: result.userRulesRevisionHeader,
            readbackRevision: confirmed.userRulesRevision,
            entryPoint: entryPoint,
          );
          provenanceSaveFailed = provOut.storeSaveFailed;
          provenanceInterrupted = provOut.interruptedByExternalUpdate;
          provenanceLegacyUnconfirmed = provOut.legacyUnconfirmed;
          outcomeMessage = provOut.message;
          if (!provenanceInterrupted) {
            undoSnapshot = RuleMutationUndoSnapshot(
              previousRules: List<String>.unmodifiable(beforeRules),
              committedRevision:
                  confirmed.userRulesRevision ?? result.userRulesRevisionHeader,
              domain: domain,
              appliedStatus: newStatus,
            );
          }
        } else {
          final optimistic = FilteringStatus(
            filters: fetched.filters,
            whitelistFilters: fetched.whitelistFilters,
            userRules: newRules,
            userRulesRevision:
                result.userRulesRevisionHeader ?? fetched.userRulesRevision,
            interval: fetched.interval,
            enabled: fetched.enabled,
          );
          _filteringStatus = optimistic;
          _serverStatus!.filteringStatus.userRules = newRules;
          await _provenanceService.syncWithCoreRules(
            serverKey: session.serverKey,
            coreRules: beforeRules,
            currentRevision: fetched.userRulesRevision,
          );
          readbackFailed = true;
          outcomeMessage = '规则已提交，但回读确认 Core 状态失败，暂未写入已确认来源记录';
        }

        // 放行或拦截域名后立即清空 AGH 缓存和系统 DNS 缓存，无需等待 TTL 过期
        unawaited(api.resetDnsCache());
        if (Platform.isAndroid) {
          unawaited(ModuleConfigService().flushSystemDnsCache());
        }
        notifyListeners();
        return BlockUnblockOutcome(
          ok: true,
          provenanceSaveFailed: provenanceSaveFailed,
          provenanceInterrupted: provenanceInterrupted,
          provenanceLegacyUnconfirmed: provenanceLegacyUnconfirmed,
          readbackFailed: readbackFailed,
          message: outcomeMessage,
          undoSnapshot: undoSnapshot,
        );
      } else {
        if (result.statusCode == 409) {
          final refreshed = await api.getFilteringRules();
          if (refreshed.successful == true &&
              refreshed.content is FilteringStatus) {
            final fs = refreshed.content as FilteringStatus;
            _filteringStatus = fs;
            _serverStatus!.filteringStatus.userRules = fs.userRules;
            await _provenanceService.syncWithCoreRules(
              serverKey: session.serverKey,
              coreRules: fs.userRules,
              currentRevision: fs.userRulesRevision,
            );
          }
          notifyListeners();
          return const BlockUnblockOutcome(
            ok: false,
            conflictDetected: true,
            message: '检测到其他客户端同时修改了自定义规则（版本冲突），已重新读取最新列表，请确认后重试',
          );
        }
        _filteringStatus = oldStatus;
        notifyListeners();
        return const BlockUnblockOutcome(ok: false, message: '提交规则失败');
      }
    });
  }

  /// Reverts a previous one-click block/unblock mutation back to its exact
  /// pre-mutation rule list only if no other modification happened in between
  /// (guarded by `expected_revision` CAS).
  Future<BlockUnblockOutcome> undoBlockUnblock(
    RuleMutationUndoSnapshot snapshot,
  ) async {
    if (_serverStatus == null) {
      return const BlockUnblockOutcome(ok: false, message: '未加载服务器状态');
    }
    final api = _serversProvider?.apiClient2;
    if (api == null) {
      return const BlockUnblockOutcome(ok: false, message: '未连接服务器');
    }

    return ServerRuleWriteQueue.run(api.server, (session) async {
      final rules = await api.getFilteringRules();
      if (rules.successful != true || rules.content is! FilteringStatus) {
        return const BlockUnblockOutcome(
          ok: false,
          message: '读取当前自定义规则失败，未执行撤销',
        );
      }

      final fetched = rules.content as FilteringStatus;
      if (snapshot.committedRevision != null &&
          snapshot.committedRevision!.isNotEmpty &&
          fetched.userRulesRevision != null &&
          fetched.userRulesRevision!.isNotEmpty &&
          fetched.userRulesRevision != snapshot.committedRevision) {
        return const BlockUnblockOutcome(
          ok: false,
          conflictDetected: true,
          message: '期间自定义规则已发生其他变更，为防止覆盖已取消撤销',
        );
      }

      final previousRules = List<String>.from(snapshot.previousRules);
      final result = await api.postFilteringRules(
        data: {
          'rules': previousRules,
          if (fetched.userRulesRevision != null &&
              fetched.userRulesRevision!.isNotEmpty)
            'expected_revision': fetched.userRulesRevision,
        },
      );

      if (result.successful == true) {
        session.bumpLocalEpoch();
        final confirmRes = await api.getFilteringRules();
        if (confirmRes.successful == true &&
            confirmRes.content is FilteringStatus) {
          final confirmed = confirmRes.content as FilteringStatus;
          _filteringStatus = confirmed;
          _serverStatus!.filteringStatus.userRules = confirmed.userRules;
          await _provenanceService.syncWithCoreRules(
            serverKey: session.serverKey,
            coreRules: confirmed.userRules,
            currentRevision: confirmed.userRulesRevision,
          );
        } else {
          final optimistic = FilteringStatus(
            filters: fetched.filters,
            whitelistFilters: fetched.whitelistFilters,
            userRules: previousRules,
            userRulesRevision:
                result.userRulesRevisionHeader ?? fetched.userRulesRevision,
            interval: fetched.interval,
            enabled: fetched.enabled,
          );
          _filteringStatus = optimistic;
          _serverStatus!.filteringStatus.userRules = previousRules;
          await _provenanceService.syncWithCoreRules(
            serverKey: session.serverKey,
            coreRules: previousRules,
            currentRevision: optimistic.userRulesRevision,
          );
        }

        unawaited(api.resetDnsCache());
        if (Platform.isAndroid) {
          unawaited(ModuleConfigService().flushSystemDnsCache());
        }
        notifyListeners();
        return const BlockUnblockOutcome(ok: true);
      }

      if (result.statusCode == 409) {
        return const BlockUnblockOutcome(
          ok: false,
          conflictDetected: true,
          message: '期间自定义规则已发生其他变更，为防止覆盖已取消撤销',
        );
      }
      return const BlockUnblockOutcome(ok: false, message: '撤销规则变更失败');
    });
  }

  Future<bool> blockUnblockDomain(
      {required String domain, required String newStatus}) async {
    final res = await blockUnblockDomainDetailed(
      domain: domain,
      newStatus: newStatus,
    );
    return res.ok;
  }
}
