import 'package:uuid/uuid.dart';

import '../models/position.dart';
import 'transactions.dart';

/// One BUY or SELL row from a Revolut trading statement.
class TradeRow {
  TradeRow({
    required this.date,
    required this.ticker,
    required this.isBuy,
    required this.quantity,
    required this.price,
    required this.currency,
    required this.key,
  });

  final DateTime date;
  final String ticker;
  final bool isBuy;
  final double quantity;
  final double price;
  final String currency;

  /// Identifies the row so importing the same statement twice adds nothing.
  final String key;
}

class ImportResult {
  ImportResult({required this.added, required this.closed, required this.skipped, required this.warnings});
  final int added;
  final int closed;

  /// Trades not added because they were already recorded.
  final int skipped;
  final List<String> warnings;

  int get sales => closed;
}

/// True when [existing] already holds a trade that is [t]: same stock,
/// direction and share count, a price within 0.5%, and a date within a day
/// (screenshots carry local time, CSV statements UTC, and some only a date).
bool isAlreadyRecorded(TradeRow t, List<Trade> existing) {
  bool close(double a, double b, double rel) => (a - b).abs() <= (a.abs() > b.abs() ? a.abs() : b.abs()) * rel + 1e-9;
  return existing.any((e) =>
      e.ticker == t.ticker &&
      e.isBuy == t.isBuy &&
      close(e.quantity, t.quantity, 1e-6) &&
      close(e.price, t.price, 0.005) &&
      e.date.difference(t.date).inHours.abs() <= 36);
}

/// Reads the CSV that Revolut exports from
/// Invest → ··· → Documents → Brokerage account → Account statement → Excel/CSV.
///
/// Expected header (Revolut's current format):
///   Date,Ticker,Type,Quantity,Price per share,Total Amount,Currency,FX Rate
/// Rows whose Type is not a BUY or SELL (dividends, top-ups, fees) are ignored.
class RevolutImporter {
  static List<TradeRow> parse(String csv) {
    final rows = _parseCsv(csv.replaceAll('\r\n', '\n').replaceAll('\uFEFF', ''));
    if (rows.isEmpty) return [];
    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int col(List<String> names) => header.indexWhere((h) => names.any((n) => h == n || h.startsWith(n)));

    final iDate = col(['date']);
    final iTicker = col(['ticker', 'symbol']);
    final iType = col(['type']);
    final iQty = col(['quantity']);
    final iPrice = col(['price per share', 'price']);
    final iCur = col(['currency']);
    if ([iDate, iTicker, iType, iQty, iPrice].contains(-1)) {
      throw const FormatException(
          'This does not look like a Revolut trading statement. Expected the columns Date, Ticker, Type, Quantity, Price per share.');
    }

    final out = <TradeRow>[];
    for (final r in rows.skip(1)) {
      if (r.length <= [iDate, iTicker, iType, iQty, iPrice].reduce((a, b) => a > b ? a : b)) continue;
      final type = r[iType].toUpperCase();
      final isBuy = type.contains('BUY');
      final isSell = type.contains('SELL');
      if (!isBuy && !isSell) continue;
      final ticker = r[iTicker].trim();
      final date = DateTime.tryParse(r[iDate].trim());
      final qty = _num(r[iQty]);
      final price = _num(r[iPrice]);
      if (ticker.isEmpty || date == null || qty == null || price == null || qty == 0) continue;
      final currency = iCur >= 0 && r[iCur].trim().isNotEmpty ? r[iCur].trim() : _currencyFrom(r[iPrice]);
      out.add(TradeRow(
        date: date,
        ticker: ticker,
        isBuy: isBuy,
        quantity: qty.abs(),
        price: price,
        currency: currency,
        key: 'revolut|${r[iDate].trim()}|$ticker|$type|${r[iQty].trim()}|${r[iPrice].trim()}',
      ));
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// Adds buys as new lots and closes open lots first-in-first-out for sells.
  /// With [skipRecorded], trades already in [positions] (entered by hand, from
  /// a screenshot or an earlier statement) are skipped too, not only rows
  /// imported before. Only trades recorded before this call count, so two
  /// identical rows in one statement are both kept.
  static ImportResult apply(
    List<TradeRow> trades,
    List<Position> positions,
    Set<String> importedKeys, {
    bool skipRecorded = true,
  }) {
    var added = 0, closed = 0, skipped = 0;
    final warnings = <String>[];
    final before = skipRecorded ? buildTrades(positions) : const <Trade>[];
    for (final t in trades) {
      if (importedKeys.contains(t.key) || isAlreadyRecorded(t, before)) {
        importedKeys.add(t.key);
        skipped++;
        continue;
      }
      importedKeys.add(t.key);
      if (t.isBuy) {
        positions.add(Position(
          id: const Uuid().v4(),
          ticker: t.ticker,
          quantity: t.quantity,
          buyPrice: t.price,
          buyDate: t.date,
          currency: t.currency,
          source: 'revolut',
        ));
        added++;
        continue;
      }
      var remaining = t.quantity;
      // Only shares bought by the end of the sale's day can have been sold.
      final dayEnd = DateTime(t.date.year, t.date.month, t.date.day, 23, 59, 59);
      final lots = positions.where((p) => p.isOpen && p.ticker == t.ticker && !p.buyDate.isAfter(dayEnd)).toList()
        ..sort((a, b) => a.buyDate.compareTo(b.buyDate));
      for (final lot in lots) {
        if (remaining <= 1e-9) break;
        if (lot.quantity <= remaining + 1e-9) {
          lot
            ..sellPrice = t.price
            ..sellDate = t.date;
          remaining -= lot.quantity;
        } else {
          // Split the lot: the sold part becomes a closed lot, the rest stays open.
          positions.add(Position(
            id: const Uuid().v4(),
            ticker: lot.ticker,
            name: lot.name,
            quantity: remaining,
            buyPrice: lot.buyPrice,
            buyDate: lot.buyDate,
            currency: lot.currency,
            sellPrice: t.price,
            sellDate: t.date,
            source: lot.source,
          ));
          lot.quantity -= remaining;
          remaining = 0;
        }
      }
      if (remaining < t.quantity - 1e-9) closed++;
      if (remaining > 1e-9) {
        warnings.add('Sold ${_fmt(remaining)} ${t.ticker} on ${t.date.toIso8601String().substring(0, 10)} '
            'but no matching buy was found (it may be in an older statement).');
      }
    }
    return ImportResult(added: added, closed: closed, skipped: skipped, warnings: warnings);
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(8).replaceFirst(RegExp(r'0+$'), '');

  static double? _num(String s) {
    final cleaned = s.replaceAll(RegExp(r'[^0-9.,\-]'), '').replaceAll(',', '');
    return double.tryParse(cleaned);
  }

  static String _currencyFrom(String s) {
    final m = RegExp(r'[A-Z]{3}').firstMatch(s);
    if (m != null) return m.group(0)!;
    if (s.contains('€')) return 'EUR';
    if (s.contains('£')) return 'GBP';
    return 'USD';
  }

  static List<List<String>> _parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n') {
        row.add(field.toString());
        field.clear();
        if (row.any((f) => f.isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    row.add(field.toString());
    if (row.any((f) => f.isNotEmpty)) rows.add(row);
    return rows;
  }
}
