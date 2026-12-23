import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:adguard_home_manager/l10n/app_localizations.dart';

import 'package:adguard_home_manager/screens/home/summary_cards.dart';
import 'package:adguard_home_manager/screens/home/protection_switch.dart';
import 'package:adguard_home_manager/services/module_config_service.dart';
import 'package:adguard_home_manager/constants/enums.dart';
import 'package:adguard_home_manager/providers/app_config_provider.dart';
import 'package:adguard_home_manager/providers/status_provider.dart';
import 'package:adguard_home_manager/providers/servers_provider.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_app_bar.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_skeleton.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_surface.dart';

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  bool _retryingSync = false;

  @override
  void initState() {
    super.initState();

    final serversProvider =
        Provider.of<ServersProvider>(context, listen: false);
    if (serversProvider.selectedServer == null ||
        serversProvider.apiClient2 == null) {
      return;
    }

    final statusProvider = Provider.of<StatusProvider>(context, listen: false);
    statusProvider.getServerStatus(
      withLoadingIndicator: statusProvider.serverStatus == null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final serversProvider = Provider.of<ServersProvider>(context);
    final statusProvider = Provider.of<StatusProvider>(context);
    final glassEnabled = isLiquidGlassEnabled(context);
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    if (serversProvider.selectedServer == null ||
        serversProvider.apiClient2 == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '未检测到 AdGuard Home 模块\n请确认已安装模块并授予 Root 权限后重启应用',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final status = statusProvider.serverStatus;
    final bottomPad = LiquidGlassMetrics.bottomScrollPadding(
      context,
      liquidGlass: glassEnabled,
    );

    final leadingIcon = Icon(
      status != null
          ? (status.generalEnabled
              ? Icons.gpp_good_rounded
              : Icons.gpp_bad_rounded)
          : Icons.shield_rounded,
      size: 26,
      color: status != null
          ? (status.generalEnabled ? Colors.green : Colors.red)
          : colorScheme.onSurfaceVariant,
    );

    final actions = [
      IconButton(
        onPressed: () => statusProvider.getServerStatus(
          withLoadingIndicator: false,
        ),
        icon: const Icon(Icons.refresh_rounded),
        tooltip: l10n.refresh,
      ),
      const SizedBox(width: 4),
    ];

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => statusProvider.getServerStatus(
          withLoadingIndicator: false,
        ),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            LiquidGlassSliverAppBar(
              title: l10n.home,
              leading: leadingIcon,
              actions: actions,
              glassEnabled: glassEnabled,
            ),
            switch (statusProvider.loadStatus) {
              LoadStatus.loading => SliverFillRemaining(
                  hasScrollBody: false,
                  child: glassEnabled
                      ? const HomeSkeletonView()
                      : Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 24),
                              Text(
                                l10n.loadingStatus,
                                style: TextStyle(
                                  fontSize: 18,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              LoadStatus.loaded => SliverPadding(
                  padding: EdgeInsets.only(top: 8, bottom: bottomPad),
                  sliver: SliverList.list(
                    children: const [
                      ProtectionSwitch(),
                      HomeSummaryCards(),
                    ],
                  ),
                ),
              LoadStatus.error => SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error, color: Colors.red, size: 48),
                          const SizedBox(height: 20),
                          Text(
                            l10n.errorLoadServerStatus,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('重新同步端口并重试'),
                            onPressed: _retryingSync
                                ? null
                                : () async {
                                    setState(() => _retryingSync = true);
                                    try {
                                      final service = ModuleConfigService();
                                      final serversProvider =
                                          Provider.of<ServersProvider>(context,
                                              listen: false);
                                      final appConfigProvider =
                                          Provider.of<AppConfigProvider>(
                                              context,
                                              listen: false);
                                      await service.reloadFirewallRules();
                                      final addr =
                                          await service.readHttpAddress();
                                      if (addr != null && addr.isNotEmpty) {
                                        appConfigProvider
                                            .setModuleHttpAddress(addr);
                                        await serversProvider
                                            .autoConnectModule(addr);
                                      }
                                      await statusProvider.getServerStatus();
                                    } finally {
                                      if (mounted) {
                                        setState(() => _retryingSync = false);
                                      }
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            },
          ],
        ),
      ),
    );
  }
}
