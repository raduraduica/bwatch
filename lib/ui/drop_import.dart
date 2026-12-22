import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import '../services/revolut_import.dart';
import '../services/trade_plan.dart';
import '../state/portfolio_controller.dart';
import 'screenshots.dart';
import 'theme.dart';

const _imageExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'tiff', 'tif'};

/// Lets the user drop a Revolut CSV statement or a broker screenshot anywhere
/// on [child]. Trades that are already recorded are never added twice.
class TradeDropZone extends StatefulWidget {
  const TradeDropZone({super.key, required this.c, required this.child});
  final PortfolioController c;
  final Widget child;

  @override
  State<TradeDropZone> createState() => _TradeDropZoneState();
}

class _TradeDropZoneState extends State<TradeDropZone> {
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _importBusy.addListener(_onBusy);
  }

  @override
  void dispose() {
    _importBusy.removeListener(_onBusy);
    super.dispose();
  }

  void _onBusy() => setState(() {});

  bool get _busy => _importBusy.value;

  Future<void> _onDrop(List<XFile> files) async {
    setState(() => _hovering = false);
    await importFiles(context, widget.c, files);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return DropTarget(
      onDragEntered: (_) => setState(() => _hovering = true),
      onDragExited: (_) => setState(() => _hovering = false),
      onDragDone: (d) => _onDrop(d.files),
      child: Stack(children: [
        widget.child,
        if (_hovering || _busy)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: th.colorScheme.primaryContainer.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: th.colorScheme.primary, width: 2),
                ),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_busy)
                      const SizedBox(width: 36, height: 36, child: CircularProgressIndicator(strokeWidth: 3))
                    else
                      Icon(Icons.file_download_outlined, size: 48, color: th.colorScheme.primary),
                    const SizedBox(height: 14),
                    Text(_busy ? 'Reading…' : 'Drop a Revolut CSV or a screenshot',
                        style: th.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      _busy
                          ? 'Claude is reading the screenshot. This takes a few seconds.'
                          : 'Purchases and sales are added; ones already recorded are skipped.',
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// True while dropped or picked files are being read; shows the overlay.
final _importBusy = ValueNotifier(false);

/// Imports Revolut CSV statements and broker screenshots, from a drop or the
/// Import button. Trades already recorded are skipped.
Future<void> importFiles(BuildContext context, PortfolioController c, List<XFile> files) async {
  final messenger = ScaffoldMessenger.of(context);
  void snack(String msg) => messenger.showSnackBar(SnackBar(content: Text(msg)));
  _importBusy.value = true;
  try {
    for (final f in files) {
      final ext = f.name.split('.').last.toLowerCase();
      if (ext == 'csv') {
        final csv = await f.readAsString();
        if (!context.mounted) return;
        await importCsvText(context, c, csv, f.name);
      } else if (_imageExtensions.contains(ext)) {
        final key = c.settings.anthropicApiKey;
        if (key.trim().isEmpty) {
          snack('Add your Anthropic API key in Settings so screenshots can be read.');
          continue;
        }
        try {
          final trades = await readTradesFromImage(key, await f.readAsBytes());
          if (!context.mounted) return;
          final currencies = {for (final p in c.positions) p.ticker: p.currency};
          final rows = rowsFromScreenshot(trades, currencyFor: (t) => currencies[t]);
          _importBusy.value = false;
          await showScreenshotReview(context, c, rows, f.name);
          _importBusy.value = true;
        } catch (e) {
          snack('${f.name}: $e');
        }
      } else {
        snack('${f.name}: use a Revolut CSV statement or a screenshot (PNG, JPG…).');
      }
    }
  } finally {
    _importBusy.value = false;
  }
}

/// Imports a Revolut statement and shows what was added and skipped.
Future<void> importCsvText(BuildContext context, PortfolioController c, String csv, String fileName) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final r = await c.importRevolut(csv);
    if (!context.mounted) return;
    await showImportSummary(context, fileName, r);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$fileName: ${e is FormatException ? e.message : e}')));
  }
}

Future<void> showImportSummary(BuildContext context, String title, ImportResult r) {
  final parts = [
    '${r.added} purchase${r.added == 1 ? '' : 's'} added',
    '${r.sales} sale${r.sales == 1 ? '' : 's'} recorded',
    if (r.skipped > 0) '${r.skipped} already recorded, skipped',
  ];
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${parts.join(' · ')}.'),
          for (final w in r.warnings) Padding(padding: const EdgeInsets.only(top: 8), child: Text('• $w')),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}

/// Lists the trades read from a screenshot. New ones are ticked; ones already
/// recorded are shown but unticked, so nothing is added twice by accident.
Future<void> showScreenshotReview(
    BuildContext context, PortfolioController c, List<ScreenshotRow> rows, String fileName) async {
  if (rows.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$fileName: no trades found.')));
    return;
  }
  final recorded = [for (final r in rows) r.row != null && c.isRecorded(r.row!)];
  final picked = [for (var i = 0; i < rows.length; i++) rows[i].row != null && !recorded[i]];

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final th = Theme.of(ctx);
        final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
        final count = picked.where((p) => p).length;
        return AlertDialog(
          title: const Text('Trades in the screenshot'),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Check what Claude read. Ticked trades are added.', style: muted),
              const SizedBox(height: 8),
              for (var i = 0; i < rows.length; i++)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: picked[i],
                  onChanged: rows[i].row == null ? null : (v) => setState(() => picked[i] = v ?? false),
                  title: Text(
                    '${rows[i].source.isBuy ? 'Buy' : 'Sell'} ${rows[i].source.ticker}  ·  '
                    '${qty(rows[i].source.quantity!)} shares'
                    '${rows[i].row == null ? '' : ' at ${money(rows[i].row!.price, rows[i].row!.currency)}'}',
                  ),
                  subtitle: Text([
                    if (rows[i].row != null) dateTime(rows[i].row!.date),
                    if (recorded[i]) 'already recorded',
                    ?rows[i].problem,
                  ].join('  ·  ')),
                  secondary: recorded[i]
                      ? Chip(label: const Text('Duplicate'), visualDensity: VisualDensity.compact, labelStyle: muted)
                      : null,
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: count == 0 ? null : () => Navigator.pop(ctx, true),
              child: Text(count == 0 ? 'Nothing new to add' : 'Add $count trade${count == 1 ? '' : 's'}'),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true || !context.mounted) return;

  final chosen = [for (var i = 0; i < rows.length; i++) if (picked[i]) rows[i].row!];
  final names = {for (final r in rows) if (r.source.name != null) r.source.ticker!: r.source.name!};
  final result = await c.addTrades(chosen, names: names);
  if (!context.mounted) return;
  if (result.warnings.isNotEmpty) {
    await showImportSummary(context, fileName, result);
  } else {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${result.added} purchase${result.added == 1 ? '' : 's'} and '
          '${result.sales} sale${result.sales == 1 ? '' : 's'} added from $fileName.'),
    ));
  }
}
