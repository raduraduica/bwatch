import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/position.dart';
import '../services/holdings.dart';
import '../state/portfolio_controller.dart';
import 'position_dialogs.dart';
import 'drop_import.dart';
import 'transactions_page.dart';
import 'following_section.dart';
import 'market_picks_section.dart';
import 'stock_filter.dart';
import 'sparkline.dart';
import 'stock_logo.dart';
import 'theme.dart';

class PortfolioPage extends StatelessWidget {
  const PortfolioPage({super.key, required this.c});
  final PortfolioController c;

  Future<void> _add(BuildContext context) async {
    final r = await showPositionDialog(
      context,
      defaultAlert: c.settings.alertPercent,
      apiKey: c.settings.anthropicApiKey,
    );
    if (r != null) await c.save(r.position, r.sales);
  }

  @override
  Widget build(BuildContext context) {
    final open = c.visibleHoldings;
    final hiddenOpen = c.holdings.length - open.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Portfolio',
          subtitle:
              (c.refreshing
                  ? 'Refreshing prices…'
                  : c.lastRefresh == null
                  ? 'Prices not loaded yet'
                  : 'Prices updated ${DateFormat.Hm().format(c.lastRefresh!)} · every ${c.settings.refreshMinutes} min') +
              (c.isFiltered ? ' · totals for the stocks shown' : ''),
          actions: [
            StockFilterButton(c: c),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Refresh prices',
              onPressed: c.refreshing ? null : c.refresh,
              icon: c.refreshing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message:
                  'Import a Revolut CSV statement or a screenshot.\nYou can also drop the file anywhere on this window.',
              child: OutlinedButton.icon(
                onPressed: () => importRevolutFlow(context, c),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Import'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _add(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add'),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              _Summary(c: c),
              const SizedBox(height: 20),
              if (c.priceErrors.isNotEmpty) ...[
                _Banner(
                  icon: Icons.warning_amber_rounded,
                  text:
                      'No price for ${c.priceErrors.keys.join(', ')}. Check the ticker uses the Yahoo Finance symbol '
                      '(European listings need a suffix, e.g. SAP.DE, ASML.AS, VUSA.L).',
                ),
                const SizedBox(height: 12),
              ],
              if (open.isEmpty && hiddenOpen > 0)
                FilteredOutNotice(c: c, what: 'the stocks you hold')
              else if (open.isEmpty)
                _Empty(onAdd: () => _add(context), onImport: () => importRevolutFlow(context, c))
              else
                for (final h in open) ...[_HoldingCard(h: h, c: c), const SizedBox(height: 10)],
              const SizedBox(height: 24),
              FollowingSection(c: c),
              const SizedBox(height: 24),
              MarketPicksSection(c: c),
            ],
          ),
        ),
      ],
    );
  }
}

/// Lets the user pick Revolut CSV statements or screenshots to import.
Future<void> importRevolutFlow(BuildContext context, PortfolioController c) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: 'Choose a Revolut CSV statement or a screenshot',
    type: FileType.custom,
    allowedExtensions: ['csv', 'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'tiff', 'tif'],
  );
  final picked = [
    for (final f in files)
      if (f.path != null) XFile(f.path!, name: f.name),
  ];
  if (picked.isEmpty || !context.mounted) return;
  await importFiles(context, c, picked);
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, required this.subtitle, this.actions = const []});
  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.headlineSmall!.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(subtitle, style: t.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.c});
  final PortfolioController c;

  @override
  Widget build(BuildContext context) {
    final t = c.visibleTotals;
    final cur = c.settings.baseCurrency;
    return LayoutBuilder(
      builder: (context, box) {
        final cards = [
          _Stat(label: 'Current value', value: money(t.value, cur), footer: 'Invested ${money(t.invested, cur)}'),
          _Stat(
            label: 'Total gain',
            value: signedMoney(t.gain, cur),
            valueColor: changeColor(context, t.gain),
            trailing: ChangePill(t.invested == 0 ? null : t.gainPercent, large: true),
            footer: 'On shares you still hold',
          ),
          _Stat(
            label: 'Today',
            value: signedMoney(t.dayChange, cur),
            valueColor: changeColor(context, t.dayChange),
            trailing: ChangePill(t.value == 0 ? null : t.dayChangePercent, large: true),
            footer: 'Since the previous close',
          ),
          _Stat(
            label: 'Realized (sold)',
            value: signedMoney(t.realized, cur),
            valueColor: changeColor(context, t.realized),
            footer: 'Profit on shares you sold',
          ),
        ];
        final perRow = box.maxWidth > 900 ? 4 : 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final w in cards) SizedBox(width: (box.maxWidth - 12 * (perRow - 1)) / perRow, child: w)],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.footer, this.valueColor, this.trailing});
  final String label;
  final String value;
  final Color? valueColor;
  final Widget? trailing;

  /// Every card has one, so all cards have the same height.
  final String footer;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: th.textTheme.labelMedium!.copyWith(color: th.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            // Fixed height so the value lines up across cards, with or without a pill.
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: th.textTheme.titleLarge!.copyWith(
                          fontWeight: FontWeight.w700,
                          color: valueColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              footer,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _HoldingCard extends StatelessWidget {
  const _HoldingCard({required this.h, required this.c});
  final Holding h;
  final PortfolioController c;

  Future<void> _addPurchase(BuildContext context) async {
    final r = await showPositionDialog(
      context,
      defaultAlert: c.settings.alertPercent,
      apiKey: c.settings.anthropicApiKey,
      ticker: h.ticker,
      currency: h.currency,
      name: h.name,
    );
    if (r != null) await c.save(r.position, r.sales);
  }

  Future<void> _sell(BuildContext context) async {
    // The whole holding as one lot, so the dialog offers every share you own.
    final all = Position(
      id: 'holding-${h.ticker}',
      ticker: h.ticker,
      name: h.name,
      quantity: h.quantity,
      buyPrice: h.averagePrice,
      buyDate: h.firstBuy,
      currency: h.currency,
      currentPrice: h.currentPrice,
    );
    final r = await showSellDialog(context, all, apiKey: c.settings.anthropicApiKey);
    if (r != null) await c.sellHolding(h.ticker, quantity: r.quantity, price: r.price, date: r.date);
  }

  Future<void> _setAlert(BuildContext context) async {
    final field = TextEditingController(text: h.alertPercent.toStringAsFixed(1));
    final v = await showDialog<double?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sell alert for ${h.ticker}'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: field,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Notify me when the gain reaches',
              suffixText: '%',
              helperText: 'Measured against your average buy price, ${money(h.averagePrice, h.currency)}',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(field.text.replaceAll(',', '.'))),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (v != null) await c.setHoldingAlert(h.ticker, v);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final threshold = h.alertPercent;
    final g = h.gainPercent;
    final hit = h.sellSignal;
    final progress = g == null || threshold <= 0 ? 0.0 : (g / threshold).clamp(0.0, 1.0);
    final hist = c.history[h.ticker];
    final sold = c.positions.where((p) => p.ticker == h.ticker && !p.isOpen).fold<double>(0, (a, p) => a + p.quantity);
    final n = h.lots.length;

    return Card(
      shape: hit
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: gainColor, width: 1.5),
            )
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showStockDetails(context, c, h.ticker),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              StockLogo(h.ticker),
              const SizedBox(width: 14),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(h.ticker, style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                        if (hit) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: gainColor, borderRadius: BorderRadius.circular(20)),
                            child: const Text(
                              'Consider selling',
                              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(h.name.isEmpty ? '—' : h.name, style: muted, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(
                      n == 1
                          ? '${qty(h.quantity)} shares · bought ${dateTime(h.firstBuy)} at ${money(h.averagePrice, h.currency)}'
                          : '${qty(h.quantity)} shares · $n purchases · average ${money(h.averagePrice, h.currency)}',
                      style: muted,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [
                          'Invested ${money(h.cost, h.currency)}',
                          'Value now ${h.value == null ? '—' : money(h.value, h.currency)}',
                          if (sold > 0) '${qty(sold)} sold earlier',
                        ].join(' · '),
                        style: th.textTheme.bodySmall!.copyWith(
                          color: th.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hist != null && hist.length > 2)
                SizedBox(width: 110, height: 40, child: Sparkline(hist)),
              const SizedBox(width: 20),
              SizedBox(
                width: 170,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      money(h.currentPrice, h.currency),
                      style: th.textTheme.titleMedium!.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text('Value ${money(h.value, h.currency)}', style: muted),
                    const SizedBox(height: 4),
                    // Shrinks instead of overflowing when amounts are long.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            signedMoney(h.gain),
                            style: TextStyle(color: changeColor(context, h.gain), fontSize: 12),
                          ),
                          const SizedBox(width: 6),
                          ChangePill(g),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 110,
                child: Tooltip(
                  message: 'Sell alert at +${threshold.toStringAsFixed(1)}% above your average buy price',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Alert +${threshold.toStringAsFixed(0)}%', style: muted),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          color: hit ? gainColor : th.colorScheme.primary,
                          backgroundColor: th.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'details':
                      await showStockDetails(context, c, h.ticker);
                    case 'research':
                      c.openResearch(h.ticker);
                    case 'buy':
                      await _addPurchase(context);
                    case 'sell':
                      await _sell(context);
                    case 'alert':
                      await _setAlert(context);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'details', child: Text('Details & purchases')),
                  const PopupMenuItem(value: 'research', child: Text('Research & AI analysis')),
                  PopupMenuItem(value: 'buy', child: Text('Add purchase of ${h.ticker}…')),
                  const PopupMenuItem(value: 'sell', child: Text('Record sale…')),
                  const PopupMenuItem(value: 'alert', child: Text('Set sell alert…')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: s.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: s.error),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd, required this.onImport});
  final VoidCallback onAdd;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          children: [
            Icon(Icons.show_chart, size: 48, color: th.colorScheme.primary),
            const SizedBox(height: 12),
            Text('No stocks yet', style: th.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Add a purchase by hand, or drop a Revolut CSV statement or a screenshot of your trades anywhere on this window.',
              textAlign: TextAlign.center,
              style: TextStyle(color: th.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onImport,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Import'),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: const Text('Add purchase')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
