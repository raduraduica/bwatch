import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../services/holdings.dart';
import '../services/transactions.dart';
import '../state/portfolio_controller.dart';
import 'portfolio_page.dart';
import 'position_dialogs.dart';
import 'stock_filter.dart';
import 'stock_logo.dart';
import 'theme.dart';

/// Every purchase and sale as its own line, newest first, like the broker's list.
class TransactionsPage extends StatelessWidget {
  const TransactionsPage({super.key, required this.c});
  final PortfolioController c;

  @override
  Widget build(BuildContext context) {
    final trades = c.visibleTrades;
    final th = Theme.of(context);
    final buys = trades.where((t) => t.isBuy).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Transactions',
        subtitle: '$buys purchases · ${trades.length - buys} sales · '
            'realized profit ${signedMoney(c.visibleTotals.realized, c.settings.baseCurrency)}'
            '${c.isFiltered ? ' · filtered' : ''}',
        actions: [StockFilterButton(c: c)],
      ),
      Expanded(
        child: trades.isEmpty && c.trades.isNotEmpty
            ? ListView(children: [FilteredOutNotice(c: c, what: 'transactions')])
            : trades.isEmpty
            ? Center(child: Text('No transactions yet.', style: TextStyle(color: th.colorScheme.onSurfaceVariant)))
            : ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (var i = 0; i < trades.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 72),
                      TradeTile(
                        t: trades[i],
                        c: c,
                        onTap: () => showStockDetails(context, c, trades[i].ticker),
                      ),
                    ],
                  ]),
                ),
              ]),
      ),
    ]);
  }
}

/// One purchase or sale: what, how many, at what price, when, and the amount.
class TradeTile extends StatelessWidget {
  const TradeTile({super.key, required this.t, required this.c, this.onTap, this.showMenu = false});
  final Trade t;
  final PortfolioController c;
  final VoidCallback? onTap;

  /// Edit / sell / undo actions, used in the stock details.
  final bool showMenu;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodyMedium!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final color = t.isBuy ? th.colorScheme.primary : gainColor;
    final sold = t.isBuy ? t.soldQuantity : 0.0;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StockLogo(
            t.ticker,
            badge: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
              ),
              child: Icon(t.isBuy ? Icons.south_west : Icons.north_east, color: Colors.white, size: 10),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t.isBuy ? 'Buy' : 'Sell'} ${t.ticker}',
                  style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('${qty(t.quantity)} share${t.quantity == 1 ? '' : 's'} · ${money(t.price, t.currency)}', style: muted),
              Text(dateTime(t.date), style: muted),
              if (t.isBuy && sold > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    t.openQuantity > 1e-9
                        ? '${qty(sold)} sold · ${qty(t.openQuantity)} still held'
                        : 'All sold',
                    style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.primary, fontWeight: FontWeight.w600),
                  ),
                ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '${t.isBuy ? '-' : '+'}${money(t.amount, t.currency)}',
              style: th.textTheme.titleMedium!.copyWith(
                fontWeight: FontWeight.w600,
                color: t.isBuy ? null : gainColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (!t.isBuy) ...[
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text('profit ${signedMoney(t.gain, t.currency)}',
                    style: th.textTheme.bodySmall!.copyWith(color: changeColor(context, t.gain))),
                const SizedBox(width: 6),
                ChangePill(t.gainPercent),
              ]),
              Text('bought at ${money(t.buyPrice, t.currency)}', style: th.textTheme.bodySmall!.copyWith(color: muted.color)),
            ],
          ]),
          const SizedBox(width: 8),
          if (showMenu) _TradeMenu(t: t, c: c) else const SizedBox(width: 8),
        ]),
      ),
    );
  }
}

class _TradeMenu extends StatelessWidget {
  const _TradeMenu({required this.t, required this.c});
  final Trade t;
  final PortfolioController c;

  @override
  Widget build(BuildContext context) {
    final open = t.lots.where((l) => l.isOpen).firstOrNull;
    return PopupMenuButton<String>(
      onSelected: (v) async {
        final key = c.settings.anthropicApiKey;
        switch (v) {
          case 'edit':
            // Editing one lot of a purchase updates the price and date of all its lots.
            final lot = t.isBuy ? (open ?? t.lots.first) : t.lots.first;
            final r = await showPositionDialog(context, existing: lot, defaultAlert: c.settings.alertPercent, apiKey: key);
            if (r != null) await c.save(r.position, r.sales);
          case 'sell':
            final r = await showSellDialog(context, open!, apiKey: key);
            if (r != null) await c.sell(open, price: r.price, date: r.date, quantity: r.quantity);
          case 'undo':
            final ok = await _confirm(context, 'Undo this sale?',
                'The ${qty(t.quantity)} shares go back to your open position.');
            if (ok) await c.undoSale(t.lots);
          case 'delete':
            final ok = await _confirm(context, 'Delete this purchase?',
                'This removes the purchase of ${qty(t.quantity)} ${t.ticker} and every sale recorded from it.');
            if (ok) {
              for (final l in [...t.lots]) {
                await c.remove(l);
              }
            }
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text(t.isBuy ? 'Edit purchase…' : 'Edit sale…')),
        if (t.isBuy && open != null) const PopupMenuItem(value: 'sell', child: Text('Record sale…')),
        if (!t.isBuy) const PopupMenuItem(value: 'undo', child: Text('Undo sale')),
        if (t.isBuy) const PopupMenuItem(value: 'delete', child: Text('Delete purchase')),
      ],
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    ) ??
    false;

/// Summary, chart and every purchase and sale of one stock.
Future<void> showStockDetails(BuildContext context, PortfolioController c, String ticker) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListenableBuilder(listenable: c, builder: (ctx, _) => _StockDetails(c: c, ticker: ticker)),
      ),
    ),
  );
}

class _StockDetails extends StatelessWidget {
  const _StockDetails({required this.c, required this.ticker});
  final PortfolioController c;
  final String ticker;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final lots = c.positions.where((p) => p.ticker == ticker).toList();
    final trades = c.trades.where((t) => t.ticker == ticker).toList();
    if (lots.isEmpty) {
      return const Padding(padding: EdgeInsets.all(32), child: Text('This stock has no transactions any more.'));
    }
    final open = lots.where((p) => p.isOpen).toList();
    final cur = lots.first.currency;
    final held = open.fold<double>(0, (a, p) => a + p.quantity);
    final cost = open.fold<double>(0, (a, p) => a + p.cost);
    final price = open.map((p) => p.currentPrice).whereType<double>().firstOrNull ?? lots.first.currentPrice;
    final value = price == null ? null : held * price;
    final unrealized = value == null ? null : value - cost;
    final realized = lots.where((p) => !p.isOpen).fold<double>(0, (a, p) => a + (p.gain ?? 0));
    final name = lots.map((p) => p.name).firstWhere((n) => n.isNotEmpty, orElse: () => '');
    final hist = c.history[ticker];
    final dayChange = open.firstOrNull?.dayChangePercent;

    Widget stat(String label, String v, {Color? color, Widget? extra}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: th.textTheme.labelMedium!.copyWith(color: th.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(v, style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700, color: color)),
            if (extra != null) ...[const SizedBox(height: 4), extra],
          ]),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StockLogo(ticker, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ticker, style: th.textTheme.headlineSmall!.copyWith(fontWeight: FontWeight.w700)),
              if (name.isNotEmpty) Text(name, style: TextStyle(color: th.colorScheme.onSurfaceVariant)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(price, cur), style: th.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
            if (dayChange != null) Row(children: [Text('today ', style: th.textTheme.bodySmall), ChangePill(dayChange)]),
          ]),
          const SizedBox(width: 8),
          IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ]),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              stat('Shares held', qty(held)),
              stat('Avg. buy price', held == 0 ? '—' : money(cost / held, cur)),
              stat('Value now', money(value, cur)),
              stat('Open profit', signedMoney(unrealized, cur),
                  color: changeColor(context, unrealized),
                  extra: cost == 0 || unrealized == null ? null : ChangePill(unrealized / cost * 100)),
              stat('Realized profit', signedMoney(realized, cur), color: changeColor(context, realized)),
            ]),
          ),
        ),
        if (c.holdingOf(ticker) case final h?) ...[
          const SizedBox(height: 12),
          _AlertEditor(key: ValueKey('alert-$ticker'), c: c, h: h),
        ],
        if (hist != null && hist.length > 2) ...[
          const SizedBox(height: 16),
          SizedBox(height: 140, child: _Chart(values: hist, buyPrice: held == 0 ? null : cost / held)),
          Text('Last month · dashed line: your average buy price', style: th.textTheme.bodySmall),
        ],
        const SizedBox(height: 20),
        Text('Transactions', style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < trades.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 72),
              TradeTile(t: trades[i], c: c, showMenu: true),
            ],
          ]),
        ),
        const SizedBox(height: 8),
        Text('Amounts are shares × price, before broker fees.', style: th.textTheme.bodySmall),
      ]),
    );
  }
}

/// Sell alert of one stock, editable in place: percentage, the price it
/// fires at, and a way back to the default from Settings.
class _AlertEditor extends StatefulWidget {
  const _AlertEditor({super.key, required this.c, required this.h});
  final PortfolioController c;
  final Holding h;

  @override
  State<_AlertEditor> createState() => _AlertEditorState();
}

class _AlertEditorState extends State<_AlertEditor> {
  late final _field = TextEditingController(text: _fmt(widget.h.alertPercent));
  bool _saving = false;

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  double? get _typed {
    final v = double.tryParse(_field.text.trim().replaceAll(',', '.'));
    return v == null || v <= 0 || v > 1000 ? null : v;
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _save(double? percent) async {
    setState(() => _saving = true);
    await widget.c.setHoldingAlert(widget.h.ticker, percent);
    if (!mounted) return;
    _field.text = _fmt(widget.c.holdingOf(widget.h.ticker)?.alertPercent ?? widget.c.settings.alertPercent);
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final h = widget.h;
    final typed = _typed;
    final changed = typed != null && (typed - h.alertPercent).abs() > 1e-9;
    final preview = typed ?? h.alertPercent;
    final target = h.averagePrice * (1 + preview / 100);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final defaultAlert = widget.c.settings.alertPercent;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          Icon(h.sellSignal ? Icons.notifications_active : Icons.notifications_none,
              color: h.sellSignal ? Colors.green.shade600 : th.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Sell alert', style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                'Notifies you when ${h.ticker} reaches ${money(target, h.currency)} '
                '(average buy ${money(h.averagePrice, h.currency)} + ${_fmt(preview)}%)'
                '${h.sellSignal && !changed ? ' · reached now' : ''}',
                style: muted,
              ),
              Text(
                h.hasOwnAlert ? 'Set for this stock' : 'Default from Settings',
                style: muted.copyWith(fontStyle: FontStyle.italic),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 96,
            child: TextField(
              controller: _field,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                suffixText: '%',
                isDense: true,
                errorText: _field.text.isNotEmpty && typed == null ? 'Invalid' : null,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => changed && !_saving ? _save(typed) : null,
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(onPressed: changed && !_saving ? () => _save(typed) : null, child: const Text('Save')),
          if (h.hasOwnAlert) ...[
            const SizedBox(width: 4),
            TextButton(
              onPressed: _saving ? null : () => _save(null),
              child: Text('Use default (${_fmt(defaultAlert)}%)'),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({required this.values, this.buyPrice});
  final List<double> values;
  final double? buyPrice;

  @override
  Widget build(BuildContext context) {
    final color = values.last >= values.first ? gainColor : lossColor;
    final all = [...values, ?buyPrice];
    final lo = all.reduce((a, b) => a < b ? a : b), hi = all.reduce((a, b) => a > b ? a : b);
    final pad = (hi - lo) * 0.1 + 0.01;
    return LineChart(LineChartData(
      minY: lo - pad,
      maxY: hi + pad,
      gridData: const FlGridData(show: false),
      titlesData: const FlTitlesData(show: false),
      borderData: FlBorderData(show: false),
      extraLinesData: buyPrice == null
          ? null
          : ExtraLinesData(horizontalLines: [
              HorizontalLine(y: buyPrice!, color: Theme.of(context).colorScheme.outline, strokeWidth: 1, dashArray: [6, 4]),
            ]),
      lineBarsData: [
        LineChartBarData(
          spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
          isCurved: true,
          barWidth: 2,
          color: color,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.2), color.withValues(alpha: 0)],
            ),
          ),
        ),
      ],
    ));
  }
}
