import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:adguard_home_manager/screens/settings/module/app_allowlist_modal.dart';

void main() {
  group('buildSharedUidGroups', () {
    test('ignores null, non-positive, and unique UIDs', () {
      final groups = buildSharedUidGroups([
        {'package': 'com.a.one', 'name': 'App A', 'uid': null},
        {'package': 'com.b.two', 'name': 'App B', 'uid': 0},
        {'package': 'com.c.three', 'name': 'App C', 'uid': -1},
        {'package': 'com.d.four', 'name': 'App D', 'uid': 10200},
      ]);
      expect(groups, isEmpty);
    });

    test('groups 2+ distinct packages sharing a UID and deduplicates repeats',
        () {
      final groups = buildSharedUidGroups([
        {'package': 'com.google.android.gms', 'name': 'Google Play 服务', 'uid': 10111},
        {'package': 'com.google.android.gsf', 'name': 'Google 服务框架', 'uid': 10111},
        {'package': 'com.google.android.gms', 'name': 'Google Play 服务', 'uid': 10111},
        {'package': 'com.example.solo', 'name': 'Solo', 'uid': 10222},
        {'package': 'com.example.x', 'name': '', 'uid': 10333},
        {'package': 'com.example.y', 'name': 'App Y', 'uid': 10333},
      ]);

      expect(groups.keys, unorderedEquals([10111, 10333]));
      expect(groups[10111]!.length, 2);
      expect(
        groups[10111]!.map((e) => e['package']),
        containsAll(['com.google.android.gms', 'com.google.android.gsf']),
      );
      expect(groups[10333]!.first['name'], 'com.example.x');
    });
  });

  group('AppAllowlistModal widget', () {
    testWidgets('renders search field and both filter chips (default system off)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppAllowlistModal(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.widgetWithText(FilterChip, '已放行 (0)'), findsOneWidget);
      final systemChipFinder = find.widgetWithText(FilterChip, '系统应用');
      expect(systemChipFinder, findsOneWidget);
      final systemChip = tester.widget<FilterChip>(systemChipFinder);
      expect(systemChip.selected, isFalse);

      await tester.tap(systemChipFinder);
      await tester.pumpAndSettle();
      final toggledChip = tester.widget<FilterChip>(systemChipFinder);
      expect(toggledChip.selected, isTrue);
    });
  });
}
