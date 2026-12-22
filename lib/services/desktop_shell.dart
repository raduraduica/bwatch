import 'package:intl/intl.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'holdings.dart';
import '../models/followed_stock.dart';
import '../state/portfolio_controller.dart';

/// The menu-bar icon, the hide-instead-of-quit window behaviour and the
/// sell notifications. The app keeps running and refreshing prices while the
/// window is hidden.
class DesktopShell with TrayListener, WindowListener {
  DesktopShell(this.controller);

  final PortfolioController controller;
  final _pct = NumberFormat('+0.0;-0.0');

  final _notifications = FlutterLocalNotificationsPlugin();
  int _nextId = 1;

  Future<void> init() async {
    // Asks macOS for permission the first time; clicking a notification opens the window.
    await _notifications.initialize(
      settings: const InitializationSettings(macOS: DarwinInitializationSettings()),
      onDidReceiveNotificationResponse: (_) => showWindow(),
    );

    await trayManager.setIcon('assets/tray_icon.png', isTemplate: true);
    await trayManager.setToolTip('BWatch');
    trayManager.addListener(this);

    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    await windowManager.setSkipTaskbar(!controller.settings.showDock);

    controller.onSellAlert = _notifySell;
    controller.onBuyAlert = _notifyBuy;
    controller.addListener(_updateTray);
    await _updateTray();
  }

  Future<void> showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> quit() async {
    await windowManager.setPreventClose(false);
    await trayManager.destroy();
    await windowManager.destroy();
  }

  Future<void> applyDockSetting() => windowManager.setSkipTaskbar(!controller.settings.showDock);

  void _notifySell(Holding h) {
    final bought = h.lots.length == 1
        ? 'bought at ${h.averagePrice.toStringAsFixed(2)}'
        : 'average buy price ${h.averagePrice.toStringAsFixed(2)} over ${h.lots.length} purchases';
    _notifications.show(
      id: _nextId++,
      title: 'Time to sell ${h.ticker}? ${_pct.format(h.gainPercent)}%',
      body: '${h.name.isEmpty ? h.ticker : h.name} is at ${h.currentPrice!.toStringAsFixed(2)} ${h.currency}, '
          '$bought. Your alert is set at +${h.alertPercent.toStringAsFixed(1)}%.',
      notificationDetails: const NotificationDetails(macOS: DarwinNotificationDetails(presentSound: true)),
      payload: h.ticker,
    );
  }

  void _notifyBuy(FollowedStock f) {
    _notifications.show(
      id: _nextId++,
      title: 'Time to buy ${f.ticker}?',
      body: '${f.name.isEmpty ? f.ticker : f.name} is at ${f.currentPrice!.toStringAsFixed(2)} ${f.currency}, '
          'under your buy price of ${f.buyBelow!.toStringAsFixed(2)} ${f.currency}.',
      notificationDetails: const NotificationDetails(macOS: DarwinNotificationDetails(presentSound: true)),
      payload: f.ticker,
    );
  }

  String _lastTitle = '';
  String _lastMenuSig = '';

  Future<void> _updateTray() async {
    // The menu bar follows the stock filter of the Portfolio page.
    final t = controller.visibleTotals;
    final open = controller.visibleHoldings;
    final title = open.isEmpty || t.invested == 0 ? '' : ' ${_pct.format(t.gainPercent)}%';
    if (title != _lastTitle) {
      _lastTitle = title;
      await trayManager.setTitle(title);
    }

    final lines = open.take(8).map((p) {
      final g = p.gainPercent;
      final flag = p.sellSignal ? '  ● sell?' : '';
      return '${p.ticker.padRight(8)} ${g == null ? '—' : '${_pct.format(g)}%'}$flag';
    }).toList();
    final updated = controller.lastRefresh == null
        ? 'Not updated yet'
        : 'Updated ${DateFormat.Hm().format(controller.lastRefresh!)}';
    final base = controller.settings.baseCurrency;
    final valueLine = t.invested == 0
        ? null
        : 'Value ${NumberFormat.compact().format(t.value)} $base  (${_pct.format(t.gain)} $base)';

    final all = controller.allTickers;
    final shown = all.where(controller.isVisible).length;
    final filterLine = shown < all.length ? 'Filtered: $shown of ${all.length} stocks' : null;

    final sig = [...lines, updated, valueLine, filterLine, controller.refreshing].join('|');
    if (sig == _lastMenuSig) return;
    _lastMenuSig = sig;

    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: 'Open BWatch'),
      MenuItem.separator(),
      if (valueLine != null) MenuItem(label: valueLine, disabled: true),
      if (filterLine != null) MenuItem(label: filterLine, disabled: true),
      for (final l in lines) MenuItem(label: l, disabled: true),
      if (open.length > lines.length) MenuItem(label: '…and ${open.length - lines.length} more', disabled: true),
      MenuItem.separator(),
      MenuItem(key: 'refresh', label: controller.refreshing ? 'Refreshing…' : 'Refresh prices now'),
      MenuItem(label: updated, disabled: true),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit BWatch'),
    ]));
  }

  @override
  void onTrayIconMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        showWindow();
      case 'refresh':
        controller.refresh();
      case 'quit':
        quit();
    }
  }

  /// Closing the window only hides it; the app stays in the menu bar.
  @override
  void onWindowClose() => windowManager.hide();
}
