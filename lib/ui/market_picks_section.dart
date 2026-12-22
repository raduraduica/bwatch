import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/market_picks.dart';
import '../state/portfolio_controller.dart';
import 'position_dialogs.dart';
import 'stock_logo.dart';
import 'theme.dart';

/// "Suggested by analysts": stocks Wall Street rates as buys, ranked by the
/// return to their average 12-month price target.
class MarketPicksSection extends StatefulWidget {
  const MarketPicksSection({super.key, required this.c});
  final PortfolioController c;

  @override
  State<MarketPicksSection> createState() => _MarketPicksSectionState();
}

class _MarketPicksSectionState extends State<MarketPicksSection> {
  static const _collapsed = 8;
  bool _all = false;

  PortfolioController get c => widget.c;

  Future<void> _buy(MarketPick p) async {
    final r = await showPositionDialog(
      context,
      defaultAlert: c.settings.alertPercent,
      apiKey: c.settings.anthropicApiKey,
      ticker: p.ticker,
      name: p.name,
      currency: p.currency,
    );
    if (r != null) await c.save(r.position, r.sales);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final picks = c.picks;
    final shown = picks == null ? const <MarketPick>[] : (_all ? picks : picks.take(_collapsed).toList());
    final owned = {for (final h in c.holdings) h.ticker};

    Widget body;
    if (picks == null && c.picksLoading) {
      body = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    } else if (picks == null || picks.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Row(children: [
          Expanded(child: Text(c.picksError ?? 'No suggestions yet.', style: muted)),
          TextButton(onPressed: () => c.loadPicks(force: true), child: const Text('Try again')),
        ]),
      );
    } else {
      body = Column(children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 72),
          _PickTile(
            p: shown[i],
            owned: owned.contains(shown[i].ticker),
            followed: c.isFollowed(shown[i].ticker),
            onTap: () => _buy(shown[i]),
            onResearch: () => c.openResearch(shown[i].ticker),
            onToggleFollow: () => c.isFollowed(shown[i].ticker)
                ? c.unfollow(shown[i].ticker)
                : c.follow(shown[i].ticker, name: shown[i].name, currency: shown[i].currency),
          ),
        ],
        if (picks.length > _collapsed) ...[
          const Divider(height: 1),
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Show fewer' : 'Show all ${picks.length}'),
          ),
        ],
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Suggested by analysts', style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              'Large stocks rated Buy by Wall Street analysts, ranked by the expected return to their '
              'average 12-month price target.',
              style: muted,
            ),
          ]),
        ),
        if (c.picksAt != null) Text('Updated ${DateFormat.Hm().format(c.picksAt!)}', style: muted),
        IconButton(
          tooltip: 'Reload suggestions',
          onPressed: c.picksLoading ? null : () => c.loadPicks(force: true),
          icon: c.picksLoading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh, size: 20),
        ),
      ]),
      const SizedBox(height: 10),
      Card(clipBehavior: Clip.antiAlias, child: body),
      const SizedBox(height: 6),
      Text(
        'Source: Yahoo Finance analyst consensus. Risk is from how strongly the stock moves with the market (beta). '
        'Price targets are often wrong; this is not financial advice. Click a stock to record a purchase, or the star to follow it.',
        style: muted,
      ),
    ]);
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.p,
    required this.owned,
    required this.followed,
    required this.onTap,
    required this.onToggleFollow,
    required this.onResearch,
  });
  final MarketPick p;
  final bool owned;
  final bool followed;
  final VoidCallback onTap;
  final VoidCallback onToggleFollow;
  final VoidCallback onResearch;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final risk = switch (p.risk) {
      PickRisk.lower => ('Lower risk', Colors.teal),
      PickRisk.medium => ('Medium risk', Colors.amber.shade800),
      PickRisk.higher => ('Higher risk', Colors.deepOrange),
      PickRisk.unknown => ('Risk unknown', th.colorScheme.onSurfaceVariant),
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          StockLogo(p.ticker),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(p.name,
                      overflow: TextOverflow.ellipsis,
                      style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 6),
                Text(p.ticker, style: muted),
                if (owned) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: th.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text('You own it',
                        style: TextStyle(fontSize: 11, color: th.colorScheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
                  ),
                ],
              ]),
              const SizedBox(height: 2),
              Text.rich(TextSpan(style: muted, children: [
                TextSpan(text: risk.$1, style: TextStyle(color: risk.$2, fontWeight: FontWeight.w600)),
                TextSpan(text: ' · ${p.ratingLabel} · ${p.analysts} analysts'),
              ])),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '+${p.expectedReturn.toStringAsFixed(2)}%',
              style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700, color: Colors.green.shade600),
            ),
            Text('${money(p.price, p.currency)} → ${money(p.target, p.currency)}', style: muted),
          ]),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Research & AI analysis',
            onPressed: onResearch,
            icon: Icon(Icons.travel_explore, color: th.colorScheme.onSurfaceVariant),
          ),
          IconButton(
            tooltip: followed ? "Stop following" : "Follow: add to Stocks I'm following",
            onPressed: onToggleFollow,
            icon: Icon(
              followed ? Icons.star : Icons.star_border,
              color: followed ? Colors.amber.shade700 : th.colorScheme.onSurfaceVariant,
            ),
          ),
          Icon(Icons.chevron_right, color: th.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}
