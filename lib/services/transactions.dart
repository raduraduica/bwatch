import '../models/position.dart';

/// One line in the transaction list: a purchase or a sale, as the broker shows it.
///
/// Lots are stored split (a partial sale cuts a sold lot off the purchase), so a
/// purchase line adds its lots back together, and a sale line joins the lots
/// sold at the same moment and price.
class Trade {
  Trade({
    required this.isBuy,
    required this.ticker,
    required this.name,
    required this.quantity,
    required this.price,
    required this.date,
    required this.currency,
    required this.lots,
    this.buyPrice,
  });

  final bool isBuy;
  final String ticker;
  final String name;
  final double quantity;
  final double price;
  final DateTime date;
  final String currency;

  /// The stored lots behind this line.
  final List<Position> lots;

  /// For a sale: the average price the sold shares were bought at.
  final double? buyPrice;

  double get amount => quantity * price;

  /// Profit of a sale before fees.
  double? get gain => isBuy || buyPrice == null ? null : (price - buyPrice!) * quantity;
  double? get gainPercent => isBuy || buyPrice == null || buyPrice == 0 ? null : (price - buyPrice!) / buyPrice! * 100;

  /// For a purchase: shares still held from it.
  double get openQuantity => lots.where((l) => l.isOpen).fold(0, (a, l) => a + l.quantity);
  double get soldQuantity => lots.where((l) => !l.isOpen).fold(0, (a, l) => a + l.quantity);
}

/// Lots cut from the same purchase share ticker, buy time and buy price.
String purchaseKey(Position p) => '${p.ticker}|${p.buyDate.toIso8601String()}|${p.buyPrice}';

/// Every purchase and sale, newest first.
List<Trade> buildTrades(Iterable<Position> positions) {
  final purchases = <String, List<Position>>{};
  final sales = <String, List<Position>>{};
  for (final p in positions) {
    purchases.putIfAbsent(purchaseKey(p), () => []).add(p);
    if (!p.isOpen) {
      sales.putIfAbsent('${p.ticker}|${p.sellDate!.toIso8601String()}|${p.sellPrice}', () => []).add(p);
    }
  }

  String nameOf(List<Position> lots) => lots.map((l) => l.name).firstWhere((n) => n.isNotEmpty, orElse: () => '');

  final trades = <Trade>[
    for (final lots in purchases.values)
      Trade(
        isBuy: true,
        ticker: lots.first.ticker,
        name: nameOf(lots),
        quantity: lots.fold(0, (a, l) => a + l.quantity),
        price: lots.first.buyPrice,
        date: lots.first.buyDate,
        currency: lots.first.currency,
        lots: lots,
      ),
    for (final lots in sales.values)
      () {
        final q = lots.fold<double>(0, (a, l) => a + l.quantity);
        return Trade(
          isBuy: false,
          ticker: lots.first.ticker,
          name: nameOf(lots),
          quantity: q,
          price: lots.first.sellPrice!,
          date: lots.first.sellDate!,
          currency: lots.first.currency,
          lots: lots,
          buyPrice: lots.fold<double>(0, (a, l) => a + l.buyPrice * l.quantity) / q,
        );
      }(),
  ];
  // Newest first; on the same instant a sale comes after the buy it sells.
  trades.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : (a.isBuy ? 1 : -1);
  });
  return trades;
}
