import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'services/desktop_shell.dart';
import 'state/portfolio_controller.dart';
import 'ui/advisor_page.dart';
import 'ui/drop_import.dart';
import 'ui/transactions_page.dart';
import 'ui/portfolio_page.dart';
import 'ui/research_page.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  final controller = PortfolioController();
  await controller.init();
  final shell = DesktopShell(controller);

  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(1180, 780),
      minimumSize: Size(900, 600),
      center: true,
      title: 'BWatch',
      titleBarStyle: TitleBarStyle.hidden,
    ),
    () async {
      await shell.init();
      await shell.showWindow();
    },
  );

  runApp(BWatchApp(controller: controller, shell: shell));
}

class BWatchApp extends StatelessWidget {
  const BWatchApp({super.key, required this.controller, required this.shell});
  final PortfolioController controller;
  final DesktopShell shell;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'BWatch',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: HomeShell(c: controller, shell: shell),
      );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.c, required this.shell});
  final PortfolioController c;
  final DesktopShell shell;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

const double _sidebarWidth = 112;

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _researchTab = 3, _settingsTab = 4;

  @override
  void initState() {
    super.initState();
    widget.c.onShowResearch = () => setState(() => _index = _researchTab);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: widget.c,
        builder: (context, _) {
          final alerts = widget.c.holdings.where((h) => h.sellSignal).length;
          final pages = [
            PortfolioPage(c: widget.c),
            TransactionsPage(c: widget.c),
            AdvisorPage(c: widget.c, openSettings: () => setState(() => _index = _settingsTab)),
            ResearchPage(c: widget.c, openSettings: () => setState(() => _index = _settingsTab)),
            SettingsPage(
              c: widget.c,
              onDockChanged: widget.shell.applyDockSetting,
              onImport: () => importRevolutFlow(context, widget.c),
            ),
          ];
          return TradeDropZone(c: widget.c, child: Row(children: [
            // Leaves room for the macOS traffic lights over the hidden title bar.
            DragToMoveArea(
              child: Container(
                width: _sidebarWidth,
                color: th.colorScheme.surfaceContainerLow,
                padding: const EdgeInsets.only(top: 44),
                child: NavigationRail(
                  // Wide enough for "Transactions"; the rail centres each label in this width.
                  minWidth: _sidebarWidth,
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [th.colorScheme.primary, th.colorScheme.tertiary]),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.trending_up, color: Colors.white),
                    ),
                  ),
                  destinations: [
                    NavigationRailDestination(
                      icon: Badge(
                        isLabelVisible: alerts > 0,
                        backgroundColor: gainColor,
                        label: Text('$alerts'),
                        child: const Icon(Icons.pie_chart_outline),
                      ),
                      selectedIcon: const Icon(Icons.pie_chart),
                      label: const Text('Portfolio'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.receipt_long_outlined),
                      selectedIcon: Icon(Icons.receipt_long),
                      label: Text('Transactions'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      selectedIcon: Icon(Icons.auto_awesome),
                      label: Text('AI ideas'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.travel_explore_outlined),
                      selectedIcon: Icon(Icons.travel_explore),
                      label: Text('Research'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: Text('Settings'),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: !widget.c.loaded
                  ? const Center(child: CircularProgressIndicator())
                  : Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: IndexedStack(index: _index, children: pages),
                    ),
            ),
          ]));
        },
      ),
    );
  }
}
