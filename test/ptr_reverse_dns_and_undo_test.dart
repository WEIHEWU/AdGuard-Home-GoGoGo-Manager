import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adguard_home_manager/functions/ptr_reverse_dns.dart';
import 'package:adguard_home_manager/models/dns_statistics.dart';
import 'package:adguard_home_manager/models/filtering_status.dart';
import 'package:adguard_home_manager/models/server.dart';
import 'package:adguard_home_manager/models/server_status.dart';
import 'package:adguard_home_manager/providers/servers_provider.dart';
import 'package:adguard_home_manager/providers/status_provider.dart';
import 'package:adguard_home_manager/services/api_client.dart';
import 'package:adguard_home_manager/services/manual_rule_provenance_service.dart';
import 'package:adguard_home_manager/services/module_config_service.dart';

class _UndoFakeApiClient extends ApiClientV2 {
  List<String> userRules;
  String revision = 'rev-1';
  int revCounter = 1;

  _UndoFakeApiClient({
    required super.server,
    required List<String> initialRules,
  }) : userRules = List<String>.from(initialRules);

  @override
  Future<ApiResponse> getFilteringRules() async {
    return ApiResponse(
      successful: true,
      content: FilteringStatus(
        filters: const [],
        whitelistFilters: const [],
        userRules: List<String>.from(userRules),
        userRulesRevision: revision,
        interval: 24,
        enabled: true,
      ),
    );
  }

  @override
  Future<ApiResponse> postFilteringRules({
    required Map<String, dynamic> data,
  }) async {
    final expected = data['expected_revision'] as String?;
    if (expected != null && expected != revision) {
      return const ApiResponse(successful: false, statusCode: 409);
    }
    userRules = List<String>.from((data['rules'] as List).cast<String>());
    revCounter++;
    revision = 'rev-$revCounter';
    return ApiResponse(
      successful: true,
      headers: {'x-user-rules-revision': revision},
    );
  }

  @override
  Future<ApiResponse> resetDnsCache() async {
    return const ApiResponse(successful: true);
  }
}

ServerStatus _makeServerStatus(List<String> rules) {
  return ServerStatus(
    generalEnabled: true,
    filteringEnabled: true,
    safeBrowsingEnabled: false,
    parentalControlEnabled: false,
    timeGeneralDisabled: 0,
    dhcpAvailable: false,
    stats: DnsStatistics(
      timeUnits: 'hours',
      numDnsQueries: 0,
      numBlockedFiltering: 0,
      avgProcessingTime: 0,
      topQueriedDomains: const [],
      topBlockedDomains: const [],
      topUpstreamResponses: const [],
      topUpstreamsAvgTime: const [],
      dnsQueries: const [],
      blockedFiltering: const [],
    ),
    filteringStatus: FilteringStatus(
      filters: const [],
      whitelistFilters: const [],
      userRules: List<String>.from(rules),
      interval: 24,
      enabled: true,
    ),
    serverVersion: 'v2026-12-09',
  );
}

void main() {
  group('parsePtrReverseDns', () {
    test('restores full IPv4 in-addr.arpa with or without trailing dot', () {
      final r1 = parsePtrReverseDns('1.1.168.192.in-addr.arpa');
      expect(r1, isNotNull);
      expect(r1!.isIpv6, isFalse);
      expect(r1.restoredIp, '192.168.1.1');

      final r2 = parsePtrReverseDns('8.8.8.8.in-addr.arpa.');
      expect(r2?.restoredIp, '8.8.8.8');
    });

    test('restores partial IPv4 arpa subnet', () {
      final r = parsePtrReverseDns('168.192.in-addr.arpa');
      expect(r, isNotNull);
      expect(r!.restoredIp, '192.168.*');
    });

    test('restores canonical IPv6 ip6.arpa addresses (::1 and 2001:db8::1)', () {
      final loopback = parsePtrReverseDns(
        '1.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.ip6.arpa',
      );
      expect(loopback, isNotNull);
      expect(loopback!.isIpv6, isTrue);
      expect(loopback.restoredIp, '::1');

      final doc = parsePtrReverseDns(
        '1.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.8.b.d.0.1.0.0.2.ip6.arpa.',
      );
      expect(doc, isNotNull);
      expect(doc!.isIpv6, isTrue);
      expect(doc.restoredIp, '2001:db8::1');
    });

    test('recognizes non-arpa PTR query type without fabricating IP', () {
      final r = parsePtrReverseDns('_services._dns-sd._udp.local', queryType: 'PTR');
      expect(r, isNotNull);
      expect(r!.restoredIp, isNull);
    });

    test('returns null for ordinary A/AAAA queries', () {
      expect(parsePtrReverseDns('example.com', queryType: 'A'), isNull);
      expect(parsePtrReverseDns('crypto.cloudflare.com', queryType: 'HTTPS'), isNull);
    });
  });

  group('ModuleConfigService.resolveFilterFileName', () {
    test('resolves built-in shiyi-gogogo and GOODBYEADS allowlist names', () {
      expect(
        ModuleConfigService.resolveFilterFileName(
          '/data/adb/agh/bin/data/filters/1796697949.txt',
        ),
        '拾遗·双模拦截规则',
      );
      expect(
        ModuleConfigService.resolveFilterFileName('1796697950.txt'),
        '拾遗·双模放行规则',
      );
      expect(
        ModuleConfigService.resolveFilterFileName('1721861844.txt'),
        'GOODBYEADS 放行规则',
      );
    });
  });

  group('StatusProvider.undoBlockUnblock', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('restores exact pre-mutation rule list including pre-existing block rule', () async {
      final server = Server(
        id: 'local',
        name: 'Local',
        connectionMethod: 'http',
        domain: '127.0.0.1',
        port: 3000,
        defaultServer: true,
        authToken: null,
        runningOnHa: false,
      );
      final fakeApi = _UndoFakeApiClient(
        server: server,
        initialRules: const [r'||ads.example.com^$important', r'||keep.example.com^'],
      );
      final serversProvider = ServersProvider();
      serversProvider.setSelectedServer(server);
      serversProvider.setApiClient2(fakeApi);

      final statusProvider = StatusProvider(
        provenanceService: ManualRuleProvenanceService.instance,
      );
      statusProvider.update(serversProvider);
      statusProvider.setServerStatusData(
        data: _makeServerStatus(fakeApi.userRules),
      );

      final outcome = await statusProvider.blockUnblockDomainDetailed(
        domain: 'ads.example.com',
        newStatus: 'unblock',
      );
      expect(outcome.ok, isTrue);
      expect(outcome.undoSnapshot, isNotNull);
      expect(
        fakeApi.userRules,
        equals(const [r'||keep.example.com^', r'@@||ads.example.com^$important']),
      );

      final undoRes = await statusProvider.undoBlockUnblock(outcome.undoSnapshot!);
      expect(undoRes.ok, isTrue);
      expect(
        fakeApi.userRules,
        equals(const [r'||ads.example.com^$important', r'||keep.example.com^']),
      );
    });

    test('rejects undo cleanly if another edit changed revision in between', () async {
      final server = Server(
        id: 'local-2',
        name: 'Local2',
        connectionMethod: 'http',
        domain: '127.0.0.1',
        port: 3000,
        defaultServer: true,
        authToken: null,
        runningOnHa: false,
      );
      final fakeApi = _UndoFakeApiClient(
        server: server,
        initialRules: const [r'||keep.example.com^'],
      );
      final serversProvider = ServersProvider();
      serversProvider.setSelectedServer(server);
      serversProvider.setApiClient2(fakeApi);

      final statusProvider = StatusProvider(
        provenanceService: ManualRuleProvenanceService.instance,
      );
      statusProvider.update(serversProvider);
      statusProvider.setServerStatusData(
        data: _makeServerStatus(fakeApi.userRules),
      );

      final outcome = await statusProvider.blockUnblockDomainDetailed(
        domain: 'tracker.example.com',
        newStatus: 'block',
      );
      expect(outcome.ok, isTrue);
      expect(outcome.undoSnapshot, isNotNull);

      // Simulate external concurrent edit bumping revision.
      fakeApi.userRules.add(r'||external.example.com^');
      fakeApi.revision = 'rev-external-99';

      final undoRes = await statusProvider.undoBlockUnblock(outcome.undoSnapshot!);
      expect(undoRes.ok, isFalse);
      expect(undoRes.conflictDetected, isTrue);
      expect(fakeApi.userRules, contains(r'||external.example.com^'));
    });
  });
}
