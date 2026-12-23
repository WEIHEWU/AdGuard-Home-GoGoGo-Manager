import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:adguard_home_manager/constants/colors.dart';
import 'package:adguard_home_manager/l10n/app_localizations.dart';
import 'package:adguard_home_manager/providers/app_config_provider.dart';
import 'package:adguard_home_manager/providers/dns_provider.dart';
import 'package:adguard_home_manager/providers/filtering_provider.dart';
import 'package:adguard_home_manager/providers/logs_provider.dart';
import 'package:adguard_home_manager/providers/servers_provider.dart';
import 'package:adguard_home_manager/providers/status_provider.dart';
import 'package:adguard_home_manager/widgets/layout.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_dock.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_switch.dart';
import 'package:adguard_home_manager/widgets/miuix_theme_scope.dart';

void main() {
  group('AppConfigProvider.liquidGlassEnabled', () {
    test('defaults to true and persists toggle to SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = AppConfigProvider(sharedPreferencesInstance: prefs);
      provider.saveFromSharedPreferences();
      expect(provider.liquidGlassEnabled, isTrue);

      int notifies = 0;
      provider.addListener(() => notifies++);

      final ok = await provider.setLiquidGlassEnabled(false);
      expect(ok, isTrue);
      expect(provider.liquidGlassEnabled, isFalse);
      expect(prefs.getBool('liquidGlassEnabled'), isFalse);
      expect(notifies, 1);

      final reloaded = AppConfigProvider(sharedPreferencesInstance: prefs);
      reloaded.saveFromSharedPreferences();
      expect(reloaded.liquidGlassEnabled, isFalse);
    });
  });

  group('LiquidGlassDock widget', () {
    testWidgets('selects tab on tap and snaps to dragged target on release',
        (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: StatefulBuilder(
              builder: (context, setState) => LiquidGlassDock(
                currentIndex: selected,
                onSelected: (i) => setState(() => selected = i),
                items: const [
                  LiquidGlassDockItem(icon: Icons.home_rounded, label: '首页'),
                  LiquidGlassDockItem(
                      icon: Icons.list_alt_rounded, label: '日志'),
                  LiquidGlassDockItem(icon: Icons.shield_rounded, label: '规则'),
                  LiquidGlassDockItem(
                      icon: Icons.settings_rounded, label: '设置'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('首页'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);

      await tester.tap(find.text('日志'));
      await tester.pumpAndSettle();
      expect(selected, 1);

      // Drag from left-ish toward far right to snap to tab 3 ('设置')
      final dockRect = tester.getRect(find.byType(LiquidGlassDock));
      await tester.dragFrom(
        Offset(dockRect.left + dockRect.width * 0.25, dockRect.center.dy),
        Offset(dockRect.width * 0.65, 0),
      );
      await tester.pumpAndSettle();
      expect(selected, 3);
    });
  });

  group('LiquidGlassSwitch widget', () {
    testWidgets('toggles on tap in glass mode and falls back to MiuixSwitch when disabled',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final appConfig = AppConfigProvider(sharedPreferencesInstance: prefs)
        ..saveFromSharedPreferences();
      bool val = false;

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appConfig,
          child: MiuixThemeScope(
            lightSeed: colors[0],
            darkSeed: colors[0],
            brightness: Brightness.light,
            builder: (context, _, __) => MaterialApp(
              home: Scaffold(
                body: Center(
                  child: StatefulBuilder(
                    builder: (ctx, setState) => LiquidGlassSwitch(
                      value: val,
                      onChanged: (next) => setState(() => val = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MiuixSwitch), findsNothing);
      await tester.tap(find.byType(LiquidGlassSwitch));
      await tester.pumpAndSettle();
      expect(val, isTrue);

      await appConfig.setLiquidGlassEnabled(false);
      await tester.pumpAndSettle();
      expect(find.byType(MiuixSwitch), findsOneWidget);
    });
  });

  group('Layout hot-switches between LiquidGlassDock and MiuixNavigationBar',
      () {
    testWidgets('switches navigation bar immediately when setting toggles',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final appConfig = AppConfigProvider(sharedPreferencesInstance: prefs)
        ..saveFromSharedPreferences();
      final servers = ServersProvider();
      final status = StatusProvider()..update(servers);
      final filtering = FilteringProvider()..update(servers, status);
      final logs = LogsProvider()..update(servers);
      final dns = DnsProvider()..update(servers);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appConfig),
            ChangeNotifierProvider.value(value: servers),
            ChangeNotifierProvider.value(value: status),
            ChangeNotifierProvider.value(value: filtering),
            ChangeNotifierProvider.value(value: logs),
            ChangeNotifierProvider.value(value: dns),
          ],
          child: MiuixThemeScope(
            lightSeed: colors[0],
            darkSeed: colors[0],
            brightness: Brightness.light,
            builder: (context, _, __) => const MaterialApp(
              locale: Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Layout(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LiquidGlassDock), findsOneWidget);
      expect(find.byType(MiuixNavigationBar), findsNothing);

      await appConfig.setLiquidGlassEnabled(false);
      await tester.pumpAndSettle();

      expect(find.byType(LiquidGlassDock), findsNothing);
      expect(find.byType(MiuixNavigationBar), findsOneWidget);
    });
  });
}
