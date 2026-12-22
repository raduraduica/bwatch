import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/storage.dart';
import '../state/portfolio_controller.dart';
import 'portfolio_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.c, required this.onDockChanged, required this.onImport});
  final PortfolioController c;
  final Future<void> Function() onDockChanged;
  final VoidCallback onImport;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final s = widget.c.settings;
  late final _alert = TextEditingController(text: s.alertPercent.toString());
  late final _budget = TextEditingController(text: s.budget.toStringAsFixed(0));
  late final _key = TextEditingController(text: s.anthropicApiKey);
  late final _watch = TextEditingController(text: s.watchlist);
  late int _refresh = s.refreshMinutes;
  late String _currency = s.baseCurrency;
  late String _risk = s.riskProfile;
  late bool _dock = s.showDock;
  bool _showKey = false;

  Future<void> _save() async {
    final dockChanged = _dock != s.showDock;
    final ns = Settings(
      alertPercent: double.tryParse(_alert.text.replaceAll(',', '.')) ?? s.alertPercent,
      refreshMinutes: _refresh,
      baseCurrency: _currency,
      anthropicApiKey: _key.text.trim(),
      budget: double.tryParse(_budget.text.replaceAll(',', '.')) ?? s.budget,
      riskProfile: _risk,
      watchlist: _watch.text.trim(),
      showDock: _dock,
    );
    await widget.c.saveSettings(ns);
    if (dockChanged) await widget.onDockChanged();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings saved')));
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    Widget section(String title, List<Widget> children) => Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              ...children,
            ]),
          ),
        );
    final decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Settings',
        subtitle: 'Alerts, refresh, AI and Revolut',
        actions: [FilledButton(onPressed: _save, child: const Text('Save'))],
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
          section('Prices and alerts', [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _alert,
                  inputFormatters: decimal,
                  decoration: const InputDecoration(
                    labelText: 'Notify me to sell when gain reaches',
                    suffixText: '%',
                    helperText: 'Default for every stock; each stock can override it',
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _refresh,
                  decoration: const InputDecoration(labelText: 'Refresh prices every', helperText: ' '),
                  items: const [5, 10, 15, 20, 30, 60]
                      .map((m) => DropdownMenuItem(value: m, child: Text('$m minutes')))
                      .toList(),
                  onChanged: (v) => setState(() => _refresh = v!),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _currency,
                  decoration: const InputDecoration(labelText: 'Show totals in', helperText: ' '),
                  items: const ['EUR', 'USD', 'GBP', 'RON', 'CHF']
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setState(() => _currency = v!),
                ),
              ),
            ]),
          ]),
          const SizedBox(height: 14),
          section('AI suggestions (Claude)', [
            TextField(
              controller: _key,
              obscureText: !_showKey,
              decoration: InputDecoration(
                labelText: 'Anthropic API key',
                helperText: 'Create one at platform.claude.com → API keys. Analyses are billed to that account.',
                suffixIcon: IconButton(
                  icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showKey = !_showKey),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _budget,
                  inputFormatters: decimal,
                  decoration: InputDecoration(labelText: 'Budget for new purchases', suffixText: _currency),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _risk,
                  decoration: const InputDecoration(labelText: 'Risk profile'),
                  items: const [
                    DropdownMenuItem(value: 'conservative', child: Text('Conservative')),
                    DropdownMenuItem(value: 'balanced', child: Text('Balanced')),
                    DropdownMenuItem(value: 'aggressive', child: Text('Aggressive')),
                  ],
                  onChanged: (v) => setState(() => _risk = v!),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            TextField(
              controller: _watch,
              decoration: const InputDecoration(
                labelText: 'Watchlist (optional)',
                hintText: 'NVDA, ASML.AS, renewable energy ETFs …',
              ),
            ),
          ]),
          const SizedBox(height: 14),
          section('Revolut', [
            const Text(
              'Revolut does not offer a public API for its stock accounts, so BWatch reads the statement you export:\n'
              'Revolut app → Invest → ··· → Documents → Brokerage account → Account statement → choose Excel (CSV) and the period.\n'
              'Importing the same file twice is safe: rows already imported are skipped. Prices then update live from the market.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: widget.onImport, icon: const Icon(Icons.upload_file), label: const Text('Import Revolut CSV')),
          ]),
          const SizedBox(height: 14),
          section('Menu bar', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show icon in the Dock'),
              subtitle: const Text('Turn off to live only in the menu bar. Closing the window always keeps BWatch running there.'),
              value: _dock,
              onChanged: (v) => setState(() => _dock = v),
            ),
          ]),
        ]),
      ),
    ]);
  }
}
