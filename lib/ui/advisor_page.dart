import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/position.dart';
import '../state/portfolio_controller.dart';
import 'portfolio_page.dart';
import 'position_dialogs.dart';
import 'theme.dart';

class AdvisorPage extends StatelessWidget {
  const AdvisorPage({super.key, required this.c, required this.openSettings});
  final PortfolioController c;
  final VoidCallback openSettings;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final a = c.advice;
    final hasKey = c.settings.anthropicApiKey.trim().isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'AI ideas',
        subtitle: a == null
            ? 'Claude reads your portfolio and today\'s market news'
            : 'Last analysis ${DateFormat('d MMM, HH:mm').format(a.createdAt)} · '
                'budget ${money(c.settings.budget, c.settings.baseCurrency)} · ${c.settings.riskProfile} risk',
        actions: [
          if (hasKey)
            FilledButton.icon(
              onPressed: c.adviceLoading ? null : c.runAdvisor,
              icon: c.adviceLoading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(c.adviceLoading ? 'Analyzing…' : (a == null ? 'Analyze' : 'Analyze again')),
            )
          else
            FilledButton.icon(onPressed: openSettings, icon: const Icon(Icons.key, size: 18), label: const Text('Add API key')),
        ],
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
          if (c.adviceLoading)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text('Claude is searching the news and reviewing your holdings. This usually takes one to three minutes; '
                        'you can close the window meanwhile.'),
                  ),
                ]),
              ),
            ),
          if (c.adviceError != null)
            Card(
              color: th.colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(16), child: Text(c.adviceError!)),
            ),
          if (a != null) ...[
            const SizedBox(height: 4),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Market today', style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SelectableText(a.summary, style: th.textTheme.bodyMedium!.copyWith(height: 1.45)),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            for (final action in ['BUY', 'SELL', 'HOLD']) ..._group(context, action, a.suggestions.where((s) => s.action == action).toList()),
            if (a.sources.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Sources (${a.sources.length})', style: th.textTheme.labelLarge),
                children: [
                  for (final s in a.sources)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(s, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.primary)),
                    ),
                ],
              ),
            ],
          ] else if (!c.adviceLoading && c.adviceError == null)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Column(children: [
                Icon(Icons.auto_awesome, size: 44, color: th.colorScheme.primary),
                const SizedBox(height: 12),
                Text(hasKey ? 'Press Analyze to get ideas.' : 'Add your Anthropic API key in Settings to get ideas.',
                    style: th.textTheme.titleMedium),
              ]),
            ),
          const SizedBox(height: 20),
          Text(
            'These ideas come from an AI model reading public news. They are not financial advice and can be wrong. '
            'Check them yourself before you trade.',
            style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant),
          ),
        ]),
      ),
    ]);
  }

  List<Widget> _group(BuildContext context, String action, List<Suggestion> items) {
    if (items.isEmpty) return const [];
    final label = {'BUY': 'Ideas to buy', 'SELL': 'Consider selling', 'HOLD': 'Keep holding'}[action]!;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(label, style: Theme.of(context).textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
      ),
      LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth > 820 ? 2 : 1;
        final w = (box.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final s in items) SizedBox(width: w, child: _SuggestionCard(s: s, c: c)),
        ]);
      }),
      const SizedBox(height: 18),
    ];
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.s, required this.c});
  final Suggestion s;
  final PortfolioController c;

  Color _actionColor(BuildContext context) => switch (s.action) {
        'BUY' => gainColor,
        'SELL' => lossColor,
        _ => Theme.of(context).colorScheme.onSurfaceVariant,
      };

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final ac = _actionColor(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: ac.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
              child: Text(s.action, style: TextStyle(color: ac, fontWeight: FontWeight.w700, fontSize: 11)),
            ),
            const SizedBox(width: 10),
            Text(s.ticker, style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Expanded(child: Text(s.name, style: muted, overflow: TextOverflow.ellipsis)),
            IconButton(
              tooltip: 'Copy ticker',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy, size: 16),
              onPressed: () => Clipboard.setData(ClipboardData(text: s.ticker)),
            ),
          ]),
          const SizedBox(height: 10),
          SelectableText(s.rationale, style: th.textTheme.bodyMedium!.copyWith(height: 1.4)),
          const SizedBox(height: 12),
          Wrap(spacing: 16, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _kv(context, 'Risk', s.risk),
            _kv(context, 'Confidence', '${s.confidence}%'),
            if (s.targetPrice != null) _kv(context, 'Target', money(s.targetPrice)),
            if (s.horizon.isNotEmpty) _kv(context, 'Horizon', s.horizon),
          ]),
          if (s.action == 'BUY') ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text('I bought this'),
                onPressed: () async {
                  final p = await showPositionDialog(
                    context,
                    ticker: s.ticker,
                    name: s.name,
                    defaultAlert: c.settings.alertPercent,
                    apiKey: c.settings.anthropicApiKey,
                  );
                  if (p != null) await c.save(p.position, p.sales);
                },
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final th = Theme.of(context);
    return RichText(
      text: TextSpan(style: th.textTheme.bodySmall, children: [
        TextSpan(text: '$k ', style: TextStyle(color: th.colorScheme.onSurfaceVariant)),
        TextSpan(text: v, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
