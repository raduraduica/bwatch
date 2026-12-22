import 'package:flutter/material.dart';

import '../state/portfolio_controller.dart';

/// "All stocks" / "2 of 5 stocks" button with a checklist to show or hide
/// stocks. The same filter applies to the Portfolio and Transactions pages.
class StockFilterButton extends StatelessWidget {
  const StockFilterButton({super.key, required this.c});
  final PortfolioController c;

  @override
  Widget build(BuildContext context) {
    final tickers = c.allTickers;
    if (tickers.isEmpty) return const SizedBox.shrink();
    final shown = tickers.where(c.isVisible).length;
    final filtered = shown < tickers.length;
    final scheme = Theme.of(context).colorScheme;
    final open = {for (final h in c.holdings) h.ticker};
    final names = <String, String>{
      for (final p in c.positions)
        if (p.name.isNotEmpty) p.ticker: p.name,
    };

    void toggle(String t, bool show) {
      final hidden = {...c.settings.hiddenTickers};
      show ? hidden.remove(t) : hidden.add(t);
      c.setHiddenTickers(hidden);
    }

    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
              onPressed: filtered ? () => c.setHiddenTickers({}) : null,
              child: const Text('Show all'),
            ),
            TextButton(
              onPressed: shown > 0 ? () => c.setHiddenTickers(tickers.toSet()) : null,
              child: const Text('Hide all'),
            ),
          ]),
        ),
        const Divider(height: 1),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final t in tickers)
                CheckboxMenuButton(
                  value: c.isVisible(t),
                  closeOnActivate: false,
                  onChanged: (v) => toggle(t, v ?? false),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
                    child: Row(children: [
                      Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          open.contains(t) ? (names[t] ?? '') : 'all sold',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ],
      builder: (context, menu, _) => OutlinedButton.icon(
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        style: filtered
            ? OutlinedButton.styleFrom(
                backgroundColor: scheme.primaryContainer,
                side: BorderSide(color: scheme.primary),
              )
            : null,
        icon: Icon(filtered ? Icons.filter_alt : Icons.filter_alt_outlined, size: 18),
        label: Text(filtered ? '$shown of ${tickers.length} stocks' : 'All stocks'),
      ),
    );
  }
}

/// Shown in place of a list when the filter hides everything in it.
class FilteredOutNotice extends StatelessWidget {
  const FilteredOutNotice({super.key, required this.c, required this.what});
  final PortfolioController c;
  final String what;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(children: [
        Text('The filter hides all $what.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        TextButton(onPressed: () => c.setHiddenTickers({}), child: const Text('Show all stocks')),
      ]),
    );
  }
}
