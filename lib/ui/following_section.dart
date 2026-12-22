import 'package:flutter/material.dart';

import '../models/followed_stock.dart';
import '../state/portfolio_controller.dart';
import 'position_dialogs.dart';
import 'sparkline.dart';
import 'stock_logo.dart';
import 'theme.dart';

/// "Stocks I'm following": stocks you starred, each with an optional
/// "buy below" price that sends a notification when the price drops under it.
class FollowingSection extends StatelessWidget {
  const FollowingSection({super.key, required this.c});
  final PortfolioController c;

  Future<void> _add(BuildContext context) async {
    final field = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Follow a stock'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: field,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Ticker',
              helperText: 'Yahoo Finance symbol, e.g. AAPL, SAP.DE, VUSA.L',
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, field.text), child: const Text('Follow')),
        ],
      ),
    );
    if (t != null && t.trim().isNotEmpty) await c.follow(t);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final list = c.following;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Stocks I'm following", style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    'Click a stock to get a notification when its price drops under the price you want to pay.',
                    style: muted,
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: () => _add(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Follow a stock'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          clipBehavior: Clip.antiAlias,
          child: list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    children: [
                      Icon(Icons.star_border, color: th.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Not following any stocks yet. Click the star next to a stock in "Suggested by analysts", '
                          'or add one by its ticker.',
                          style: muted,
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 72),
                      _FollowTile(f: list[i], c: c),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _FollowTile extends StatelessWidget {
  const _FollowTile({required this.f, required this.c});
  final FollowedStock f;
  final PortfolioController c;

  Future<void> _buy(BuildContext context) async {
    final r = await showPositionDialog(
      context,
      defaultAlert: c.settings.alertPercent,
      apiKey: c.settings.anthropicApiKey,
      ticker: f.ticker,
      name: f.name,
      currency: f.currency,
    );
    if (r != null) await c.save(r.position, r.sales);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final hit = f.inBuyZone;
    final dist = f.distancePercent;
    final owned = c.holdingOf(f.ticker) != null;
    final hist = c.history[f.ticker];

    final String alertText;
    if (f.buyBelow == null) {
      alertText = 'No buy alert · click to set one';
    } else if (hit) {
      alertText = 'Under your buy price of ${money(f.buyBelow, f.currency)}';
    } else {
      alertText =
          'Alert under ${money(f.buyBelow, f.currency)}'
          '${dist == null ? '' : ' · ${dist.toStringAsFixed(1)}% to go'}';
    }

    return InkWell(
      onTap: () => showBuyAlertDialog(context, c, f),
      child: Container(
        color: hit ? gainColor.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            StockLogo(f.ticker),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          f.name.isEmpty ? f.ticker : f.name,
                          overflow: TextOverflow.ellipsis,
                          style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(f.ticker, style: muted),
                      if (hit) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: gainColor, borderRadius: BorderRadius.circular(20)),
                          child: const Text(
                            'Buy zone',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (owned) ...[
                        const SizedBox(width: 8),
                        Text('You own it', style: muted.copyWith(fontWeight: FontWeight.w600)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        f.buyBelow == null ? Icons.notifications_none : Icons.notifications_active,
                        size: 14,
                        color: hit
                            ? gainColor
                            : (f.buyBelow == null ? th.colorScheme.onSurfaceVariant : th.colorScheme.primary),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          alertText,
                          overflow: TextOverflow.ellipsis,
                          style: muted.copyWith(
                            color: hit ? gainColor : null,
                            fontWeight: hit ? FontWeight.w600 : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (hist != null && hist.length > 2)
              Tooltip(
                message: f.buyBelow == null
                    ? 'Last month'
                    : 'Last month · dashed line: your buy price ${money(f.buyBelow, f.currency)}',
                child: SizedBox(width: 120, height: 40, child: Sparkline(hist, line: f.buyBelow)),
              ),
            const SizedBox(width: 20),
            SizedBox(
              width: 120,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    money(f.currentPrice, f.currency),
                    style: th.textTheme.titleMedium!.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (f.dayChangePercent != null) ...[const SizedBox(height: 2), ChangePill(f.dayChangePercent)],
                ],
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'alert':
                    await showBuyAlertDialog(context, c, f);
                  case 'buy':
                    await _buy(context);
                  case 'research':
                    c.openResearch(f.ticker);
                  case 'unfollow':
                    await c.unfollow(f.ticker);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'alert', child: Text('Set buy alert…')),
                const PopupMenuItem(value: 'research', child: Text('Research & AI analysis')),
                PopupMenuItem(value: 'buy', child: Text('Record purchase of ${f.ticker}…')),
                const PopupMenuItem(value: 'unfollow', child: Text('Stop following')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the price under which [f] should notify you.
Future<void> showBuyAlertDialog(BuildContext context, PortfolioController c, FollowedStock f) async {
  final field = TextEditingController(text: f.buyBelow?.toStringAsFixed(2) ?? '');
  final price = f.currentPrice;
  // Returns the new price, -1 to remove the alert, or null to cancel.
  final v = await showDialog<double?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text('Buy alert for ${f.ticker}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: field,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Notify me when the price is under',
                  suffixText: f.currency,
                  helperText: price == null ? 'Price not loaded yet' : 'Price now ${money(price, f.currency)}',
                ),
                onSubmitted: (t) => Navigator.pop(ctx, double.tryParse(t.replaceAll(',', '.'))),
              ),
              if (price != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final pct in [3, 5, 10, 15, 20])
                      ActionChip(
                        label: Text('−$pct%'),
                        onPressed: () => setState(() => field.text = (price * (1 - pct / 100)).toStringAsFixed(2)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (f.buyBelow != null)
            TextButton(onPressed: () => Navigator.pop(ctx, -1.0), child: const Text('Remove alert')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(field.text.replaceAll(',', '.'))),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (v == null || v == 0) return;
  await c.setBuyAlert(f.ticker, v < 0 ? null : v);
}
