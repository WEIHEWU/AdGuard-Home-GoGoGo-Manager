import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adguard_home_manager/l10n/app_localizations.dart';
import 'package:adguard_home_manager/models/logs.dart';
import 'package:adguard_home_manager/models/server.dart';
import 'package:adguard_home_manager/providers/app_config_provider.dart';
import 'package:adguard_home_manager/providers/filtering_provider.dart';
import 'package:adguard_home_manager/providers/logs_provider.dart';
import 'package:adguard_home_manager/providers/servers_provider.dart';
import 'package:adguard_home_manager/providers/status_provider.dart';
import 'package:adguard_home_manager/screens/logs/logs.dart';
import 'package:adguard_home_manager/services/api_client.dart';

class _RecordingLogsApiClient extends ApiClientV2 {
  final List<Map<String, String?>> calls = [];

  _RecordingLogsApiClient({required super.server});

  @override
  Future<ApiResponse> getLogs({
    int? count,
    int? offset,
    DateTime? olderThan,
    String? responseStatus,
    String? reason,
    String? search,
  }) async {
    calls.add({
      'responseStatus': responseStatus,
      'reason': reason,
      'search': search,
    });
    return ApiResponse(
      successful: true,
      content: LogsData(data: [], oldest: DateTime.utc(2026, 12, 23)),
    );
  }
}

Server _makeServer() => Server(
      id: 'local',
      name: 'Local',
      connectionMethod: 'http',
      domain: '127.0.0.1',
      port: 3000,
      defaultServer: true,
      authToken: null,
      runningOnHa: false,
    );

void main() {
  group('LogsProvider SNI server-side reason filter', () {
    test('sends reason=FilteredSNI and omits responseStatus for sni_blocked',
        () async {
      final server = _makeServer();
      final fakeApi = _RecordingLogsApiClient(server: server);
      final serversProvider = ServersProvider()
        ..setSelectedServer(server)
        ..setApiClient2(fakeApi);
      final logsProvider = LogsProvider()..update(serversProvider);

      logsProvider.setSelectedResultStatus(value: 'sni_blocked', refetch: false);
      final ok = await logsProvider.fetchLogs();
      expect(ok, isTrue);
      expect(fakeApi.calls.length, 1);
      expect(fakeApi.calls.last['reason'], 'FilteredSNI');
      expect(fakeApi.calls.last['responseStatus'], isNull);

      logsProvider.setSelectedResultStatus(
          value: 'sni_processed', refetch: false);
      await logsProvider.fetchLogs();
      expect(fakeApi.calls.last['reason'], 'NotFilteredSNI');
      expect(fakeApi.calls.last['responseStatus'], isNull);

      logsProvider.setSelectedResultStatus(value: 'blocked', refetch: false);
      await logsProvider.fetchLogs();
      expect(fakeApi.calls.last['reason'], isNull);
      expect(fakeApi.calls.last['responseStatus'], 'blocked');
    });
  });

  group('Logs screen SNI 拦截 ChoiceChip', () {
    testWidgets('renders SNI 拦截 chip and triggers FilteredSNI query on tap',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final server = _makeServer();
      final fakeApi = _RecordingLogsApiClient(server: server);
      final serversProvider = ServersProvider()
        ..setSelectedServer(server)
        ..setApiClient2(fakeApi);
      final appConfigProvider =
          AppConfigProvider(sharedPreferencesInstance: prefs);
      final statusProvider = StatusProvider()..update(serversProvider);
      final filteringProvider = FilteringProvider()
        ..update(serversProvider, statusProvider);
      final logsProvider = LogsProvider()..update(serversProvider);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appConfigProvider),
            ChangeNotifierProvider.value(value: serversProvider),
            ChangeNotifierProvider.value(value: statusProvider),
            ChangeNotifierProvider.value(value: filteringProvider),
            ChangeNotifierProvider.value(value: logsProvider),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Logs(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sniChipFinder = find.widgetWithText(ChoiceChip, 'SNI 拦截');
      expect(sniChipFinder, findsOneWidget);

      await tester.tap(sniChipFinder);
      await tester.pumpAndSettle();

      expect(fakeApi.calls.isNotEmpty, isTrue);
      expect(fakeApi.calls.last['reason'], 'FilteredSNI');
      expect(fakeApi.calls.last['responseStatus'], isNull);
      expect(
        logsProvider.appliedFilters.selectedResultStatus,
        'sni_blocked',
      );
    });
  });
}
