import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/position.dart';
import '../services/trade_plan.dart';
import 'screenshots.dart';
import 'theme.dart';

final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// The lot to save, plus partial sales of it to record afterwards.
typedef PositionResult = ({Position position, List<SaleInput> sales});

/// Add a new purchase, or edit one (open or sold).
Future<PositionResult?> showPositionDialog(
  BuildContext context, {
  Position? existing,
  required double defaultAlert,
  required String apiKey,
  String? ticker,
  String? currency,
  String? name,
}) {
  return showDialog<PositionResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PositionDialog(
      existing: existing,
      defaultAlert: defaultAlert,
      apiKey: apiKey,
      ticker: ticker,
      currency: currency,
      name: name,
    ),
  );
}

class _PositionDialog extends StatefulWidget {
  const _PositionDialog({
    this.existing,
    required this.defaultAlert,
    required this.apiKey,
    this.ticker,
    this.currency,
    this.name,
  });
  final Position? existing;

  /// Prefill for a new purchase of a stock you already own.
  final String? ticker;
  final String? currency;
  final String? name;
  final double defaultAlert;
  final String apiKey;

  @override
  State<_PositionDialog> createState() => _PositionDialogState();
}

class _PositionDialogState extends State<_PositionDialog> {
  final _form = GlobalKey<FormState>();
  late final _ticker = TextEditingController(text: widget.existing?.ticker ?? widget.ticker ?? '');
  late final _qty = TextEditingController(text: widget.existing == null ? '' : _num(widget.existing!.quantity));
  late final _price = TextEditingController(text: widget.existing == null ? '' : _num(widget.existing!.buyPrice));
  late final _currency = TextEditingController(text: widget.existing?.currency ?? widget.currency ?? 'USD');
  late final _alert = TextEditingController(text: widget.existing?.alertPercent?.toString() ?? '');
  late final _sellPrice = TextEditingController(text: widget.existing?.sellPrice == null ? '' : _num(widget.existing!.sellPrice!));
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late DateTime _buyDate = widget.existing?.buyDate ?? DateTime.now();
  late DateTime? _sellDate = widget.existing?.sellDate;
  late String _name = widget.existing?.name ?? widget.name ?? '';

  /// Sales of part of this lot found in a screenshot; recorded on Save.
  final _pendingSales = <SaleInput>[];

  /// What the last screenshot read found, shown inside the dialog.
  String? _notice;
  String? _error;

  Future<DateTime?> _pick(DateTime initial) =>
      showDatePicker(context: context, initialDate: initial, firstDate: DateTime(1990), lastDate: DateTime.now());

  void _fillFrom(List<ExtractedTrade> trades, {required bool sell}) {
    final editingTicker = widget.existing != null || widget.ticker != null || sell ? _ticker.text : null;
    final plan = TradePlan.from(trades, ticker: editingTicker);
    final notes = <String>[];

    setState(() {
      _error = null;
      final buy = plan.buy;
      if (!sell && buy != null) {
        _ticker.text = buy.ticker!;
        if (buy.name != null && _name.isEmpty) _name = buy.name!;
        if (buy.currency?.length == 3) _currency.text = buy.currency!;
        _qty.text = _num(buy.quantity!);
        final price = TradePlan.priceOf(buy);
        if (price != null) _price.text = _num(price);
        if (buy.date != null) _buyDate = buy.date!;
        notes.add('Bought ${_num(buy.quantity!)} ${buy.ticker}${price == null ? '' : ' at ${_num(price)}'}'
            '${buy.date == null ? '' : ' on ${date(buy.date)}'}.');
      } else if (!sell && plan.sales.isNotEmpty && widget.existing == null) {
        notes.add('This screenshot shows only a sale. Add the purchase first, then use “Record sale…” on it.');
      }

      _pendingSales.clear();
      if (plan.sales.isNotEmpty && (sell || buy != null || widget.existing != null)) {
        final held = _parse(_qty.text) ?? buy?.quantity ?? 0;
        final soldAll = held > 0 && plan.soldQuantity >= held - 1e-6;
        if (soldAll || sell) {
          // The whole lot was sold: fill the "Already sold" fields.
          _sellDate = plan.sales.last.date ?? _sellDate ?? DateTime.now();
          final avg = plan.averageSellPrice;
          if (avg != null) _sellPrice.text = _num(avg);
          notes.add('Sold all ${_num(plan.soldQuantity)} shares${avg == null ? '' : ' at ${_num(avg)}'}.');
        } else {
          // Part of the lot was sold: it is split off when you save.
          _sellDate = null;
          for (final t in plan.sales) {
            final price = TradePlan.priceOf(t);
            if (price == null) {
              notes.add('A sale of ${_num(t.quantity!)} shares has no readable price; record it with “Record sale…”.');
              continue;
            }
            _pendingSales.add((price: price, date: t.date ?? DateTime.now(), quantity: t.quantity!));
          }
        }
      }
      if (plan.others.isNotEmpty) {
        notes.add('Also in the screenshot, not added here: '
            '${plan.others.map((t) => '${t.isBuy ? 'buy' : 'sell'} ${_num(t.quantity!)} ${t.ticker}').join(', ')}.');
      }
      _notice = notes.isEmpty ? 'No trade details found in this screenshot.' : '${notes.join(' ')} Please check before saving.';
    });
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final buyDay = DateTime(_buyDate.year, _buyDate.month, _buyDate.day);
    if (_sellDate != null && _sellDate!.isBefore(buyDay) ||
        _pendingSales.any((s) => s.date.isBefore(buyDay))) {
      setState(() => _error = 'The sale date is before the purchase date. Check the dates.');
      return;
    }
    final held = _parse(_qty.text)!;
    if (_pendingSales.fold<double>(0, (a, s) => a + s.quantity) > held + 1e-6) {
      setState(() => _error = 'The sales add up to more shares than this purchase.');
      return;
    }
    final e = widget.existing;
    final ticker = _ticker.text.trim().toUpperCase();
    final p = Position(
      id: e?.id ?? const Uuid().v4(),
      ticker: ticker,
      name: e != null && e.ticker != ticker && _name == e.name ? '' : _name,
      quantity: _parse(_qty.text)!,
      buyPrice: _parse(_price.text)!,
      buyDate: _buyDate,
      currency: _currency.text.trim().toUpperCase(),
      alertPercent: _parse(_alert.text),
      sellPrice: _sellDate == null ? null : _parse(_sellPrice.text),
      sellDate: _sellDate,
      currentPrice: e?.ticker == ticker ? e?.currentPrice : null,
      previousClose: e?.ticker == ticker ? e?.previousClose : null,
      lastUpdated: e?.lastUpdated,
      notes: _notes.text.trim(),
      source: e?.source ?? 'manual',
    );
    Navigator.pop(context, (position: p, sales: [..._pendingSales]..sort((a, b) => a.date.compareTo(b.date))));
  }

  String? _req(String? v) => (v == null || _parse(v) == null || _parse(v)! <= 0) ? 'Enter a positive number' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing != null
            ? 'Edit ${widget.existing!.ticker} purchase'
            : widget.ticker != null
            ? 'Add purchase of ${widget.ticker}'
            : 'Add purchase',
      ),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ScreenshotReader(apiKey: widget.apiKey, onTrades: (t) => _fillFrom(t, sell: false)),
              if (_notice != null) ...[
                const SizedBox(height: 10),
                _Note(icon: Icons.auto_awesome, text: _notice!),
              ],
              if (_pendingSales.isNotEmpty) ...[
                const SizedBox(height: 10),
                _Note(
                  icon: Icons.call_split,
                  text: 'On save, these sales are recorded and split off this purchase '
                      '(${_num((_parse(_qty.text) ?? 0) - _pendingSales.fold<double>(0, (a, s) => a + s.quantity))} shares stay open):',
                  children: [
                    for (final sale in _pendingSales)
                      Row(children: [
                        Expanded(
                          child: Text('Sell ${_num(sale.quantity)} at ${_num(sale.price)} on ${date(sale.date)}'),
                        ),
                        IconButton(
                          tooltip: 'Don\'t record this sale',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => setState(() => _pendingSales.remove(sale)),
                        ),
                      ]),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                _Note(icon: Icons.error_outline, text: _error!, error: true),
              ],
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _ticker,
                    autofocus: widget.existing == null,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Ticker',
                      helperText: _name.isEmpty ? 'Yahoo symbol: AAPL, SAP.DE, VUSA.L' : _name,
                    ),
                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _currency,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Currency', helperText: ' '),
                    validator: (v) => v == null || v.trim().length != 3 ? '3 letters' : null,
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _qty,
                    inputFormatters: _decimal,
                    decoration: const InputDecoration(labelText: 'Shares'),
                    validator: _req,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    inputFormatters: _decimal,
                    decoration: const InputDecoration(labelText: 'Price per share'),
                    validator: _req,
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              _DateField(
                label: 'Bought on',
                value: _buyDate,
                onTap: () async {
                  final d = await _pick(_buyDate);
                  if (d != null) setState(() => _buyDate = d);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _alert,
                inputFormatters: _decimal,
                decoration: InputDecoration(
                  labelText: 'Sell alert at gain (%)',
                  hintText: 'Default: ${widget.defaultAlert.toStringAsFixed(1)}%',
                  suffixText: '%',
                ),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Already sold'),
                value: _sellDate != null,
                onChanged: (v) => setState(() => _sellDate = v ? DateTime.now() : null),
              ),
              if (_sellDate != null) ...[
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      controller: _sellPrice,
                      inputFormatters: _decimal,
                      decoration: const InputDecoration(labelText: 'Sell price per share'),
                      validator: _req,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DateField(
                      label: 'Sold on',
                      value: _sellDate!,
                      onTap: () async {
                        final d = await _pick(_sellDate!);
                        if (d != null) setState(() => _sellDate = d);
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                ScreenshotReader(
                  apiKey: widget.apiKey,
                  label: 'Fill in the sale from a screenshot',
                  onTrades: (t) => _fillFrom(t, sell: true),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes (optional)'), maxLines: 2),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.existing == null ? 'Add' : 'Save')),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.children = const [], this.error = false});
  final IconData icon;
  final String text;
  final List<Widget> children;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (error ? cs.errorContainer : cs.primaryContainer).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: error ? cs.error : cs.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text),
            ...children,
          ]),
        ),
      ]),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, required this.value, required this.onTap});
  final String label;
  final DateTime value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
          child: Text(date(value)),
        ),
      );
}

typedef SaleInput = ({double price, DateTime date, double quantity});

/// Record a sale of all or part of a lot.
Future<SaleInput?> showSellDialog(BuildContext context, Position p, {required String apiKey}) {
  return showDialog<SaleInput>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SellDialog(p: p, apiKey: apiKey),
  );
}

class _SellDialog extends StatefulWidget {
  const _SellDialog({required this.p, required this.apiKey});
  final Position p;
  final String apiKey;

  @override
  State<_SellDialog> createState() => _SellDialogState();
}

class _SellDialogState extends State<_SellDialog> {
  late final _price = TextEditingController(text: widget.p.currentPrice?.toStringAsFixed(2) ?? '');
  late final _shares = TextEditingController(text: _num(widget.p.quantity));
  DateTime _when = DateTime.now();
  final _form = GlobalKey<FormState>();

  String? _notice;

  void _fillFrom(List<ExtractedTrade> trades) {
    final p = widget.p;
    final buyDay = DateTime(p.buyDate.year, p.buyDate.month, p.buyDate.day);
    final sales = trades
        .where((t) => t.isSell && t.ticker == p.ticker && (t.date == null || !t.date!.isBefore(buyDay)))
        .toList();
    setState(() {
      if (sales.isEmpty) {
        final tickers = trades.map((t) => t.ticker).toSet().join(', ');
        _notice = 'No sale of ${p.ticker} after ${date(p.buyDate)} in this screenshot (found: $tickers).';
        return;
      }
      final t = sales.last;
      final price = TradePlan.priceOf(t);
      if (price != null) _price.text = _num(price);
      if (t.quantity! <= p.quantity + 1e-9) _shares.text = _num(t.quantity!);
      if (t.date != null) _when = t.date!;
      _notice = 'Sold ${_num(t.quantity!)} ${p.ticker}${price == null ? '' : ' at ${_num(price)}'}'
          '${t.date == null ? '' : ' on ${date(t.date)}'}'
          '${sales.length > 1 ? ' (the latest of ${sales.length} sales in the screenshot)' : ''}. Please check.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return AlertDialog(
      title: Text('Sell ${p.ticker}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ScreenshotReader(apiKey: widget.apiKey, onTrades: _fillFrom),
              if (_notice != null) ...[const SizedBox(height: 10), _Note(icon: Icons.auto_awesome, text: _notice!)],
              const SizedBox(height: 16),
              TextFormField(
                controller: _shares,
                inputFormatters: _decimal,
                decoration: InputDecoration(labelText: 'Shares sold', helperText: 'You hold ${qty(p.quantity)}'),
                validator: (v) {
                  final n = _parse(v ?? '');
                  if (n == null || n <= 0) return 'Enter a positive number';
                  if (n > p.quantity + 1e-9) return 'More than you hold';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _price,
                inputFormatters: _decimal,
                decoration: InputDecoration(labelText: 'Sell price per share', suffixText: p.currency),
                validator: (v) => (_parse(v ?? '') ?? 0) <= 0 ? 'Enter a positive number' : null,
              ),
              const SizedBox(height: 12),
              _DateField(
                label: 'Sold on',
                value: _when,
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: _when, firstDate: p.buyDate, lastDate: DateTime.now());
                  if (d != null) setState(() => _when = d);
                },
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, (price: _parse(_price.text)!, date: _when, quantity: _parse(_shares.text)!));
          },
          child: const Text('Record sale'),
        ),
      ],
    );
  }
}
