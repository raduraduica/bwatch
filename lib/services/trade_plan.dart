import '../models/position.dart';
import 'revolut_import.dart';

/// How the trades read from a screenshot map onto one purchase: the buy, the
/// sales of those shares, and anything else that has to be added separately.
class TradePlan {
  TradePlan({required this.buy, required this.sales, required this.others});

  final ExtractedTrade? buy;

  /// Sales of the same stock on or after the buy date, oldest first.
  final List<ExtractedTrade> sales;

  /// Trades of other stocks, or further buys, which this purchase does not cover.
  final List<ExtractedTrade> others;

  double get soldQuantity => sales.fold(0, (a, t) => a + t.quantity!);

  /// True when the sales cover all shares of the buy.
  bool get fullySold => buy != null && sales.isNotEmpty && soldQuantity >= buy!.quantity! - 1e-6;

  /// Average sell price weighted by shares, or null if a sale has no price.
  double? get averageSellPrice {
    if (sales.isEmpty || sales.any((t) => priceOf(t) == null)) return null;
    return sales.fold<double>(0, (a, t) => a + priceOf(t)! * t.quantity!) / soldQuantity;
  }

  static double? priceOf(ExtractedTrade t) =>
      t.price ?? (t.total != null && (t.quantity ?? 0) > 0 ? t.total! / t.quantity! : null);

  /// [ticker] narrows the plan to one stock (e.g. when editing an existing lot);
  /// otherwise the first buy in the screenshot decides.
  static TradePlan from(List<ExtractedTrade> trades, {String? ticker}) {
    final target = (ticker != null && ticker.trim().isNotEmpty)
        ? ticker.trim().toUpperCase()
        : (trades.where((t) => t.isBuy).firstOrNull ?? trades.firstOrNull)?.ticker;
    final mine = trades.where((t) => t.ticker == target).toList();
    final buy = mine.where((t) => t.isBuy).firstOrNull;
    bool notBeforeBuy(ExtractedTrade t) =>
        buy?.date == null || t.date == null || !_day(t.date!).isBefore(_day(buy!.date!));
    final sales = mine.where((t) => t.isSell && notBeforeBuy(t)).toList();
    final others = trades.where((t) => !identical(t, buy) && !sales.any((s) => identical(s, t))).toList();
    return TradePlan(buy: buy, sales: sales, others: others);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// A trade read from a screenshot, ready to add, or the reason it cannot be.
class ScreenshotRow {
  ScreenshotRow(this.source, this.row, this.problem);
  final ExtractedTrade source;
  final TradeRow? row;
  final String? problem;
}

/// Converts screenshot trades to rows the importer understands. Trades without
/// a readable price are kept with a [ScreenshotRow.problem] so they can be shown.
List<ScreenshotRow> rowsFromScreenshot(List<ExtractedTrade> trades, {String? Function(String ticker)? currencyFor}) {
  return [
    for (final t in trades)
      () {
        final price = TradePlan.priceOf(t);
        if (price == null) return ScreenshotRow(t, null, 'price not readable');
        final date = t.date ?? DateTime.now();
        final currency = t.currency ?? currencyFor?.call(t.ticker!) ?? 'USD';
        return ScreenshotRow(
          t,
          TradeRow(
            date: date,
            ticker: t.ticker!,
            isBuy: t.isBuy,
            quantity: t.quantity!,
            price: price,
            currency: currency,
            key: 'screenshot|${t.ticker}|${t.side}|${t.quantity}|$price|${date.toIso8601String()}',
          ),
          t.date == null ? 'no date in the screenshot, today is used' : null,
        );
      }(),
  ];
}
