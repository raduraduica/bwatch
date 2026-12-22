import '../models/position.dart';

/// Everything you still own of one stock: all its open purchases added up.
class Holding {
  Holding(this.lots, {required this.defaultAlert}) : assert(lots.isNotEmpty);

  /// The open lots of this stock, oldest purchase first.
  final List<Position> lots;
  final double defaultAlert;

  String get ticker => lots.first.ticker;
  String get currency => lots.first.currency;
  String get name => lots.map((l) => l.name).firstWhere((n) => n.isNotEmpty, orElse: () => '');

  double get quantity => lots.fold(0, (a, l) => a + l.quantity);
  double get cost => lots.fold(0, (a, l) => a + l.cost);

  /// Average price paid per share still held.
  double get averagePrice => quantity == 0 ? 0 : cost / quantity;

  double? get currentPrice => lots.map((l) => l.currentPrice).whereType<double>().firstOrNull;
  double? get previousClose => lots.map((l) => l.previousClose).whereType<double>().firstOrNull;

  double? get value => currentPrice == null ? null : currentPrice! * quantity;
  double? get gain => value == null ? null : value! - cost;
  double? get gainPercent => currentPrice == null || averagePrice == 0 ? null : (currentPrice! - averagePrice) / averagePrice * 100;
  double? get dayChangePercent => currentPrice == null || previousClose == null || previousClose == 0
      ? null
      : (currentPrice! - previousClose!) / previousClose! * 100;

  DateTime get firstBuy => lots.first.buyDate;

  /// The sell alert for the whole holding: the lowest percentage set on any of
  /// its purchases, otherwise the default from Settings.
  double get alertPercent {
    final own = lots.map((l) => l.alertPercent).whereType<double>();
    return own.isEmpty ? defaultAlert : own.reduce((a, b) => a < b ? a : b);
  }

  /// True when the alert was set for this stock rather than taken from Settings.
  bool get hasOwnAlert => lots.any((l) => l.alertPercent != null);

  /// The price at which the sell alert fires.
  double get alertPrice => averagePrice * (1 + alertPercent / 100);

  bool get sellSignal => (gainPercent ?? double.negativeInfinity) >= alertPercent;

  /// Whether the alert for this holding has already been shown.
  bool get alerted => lots.any((l) => l.alerted);
  set alerted(bool v) {
    for (final l in lots) {
      l.alerted = v;
    }
  }
}

/// One holding per stock, best performer first.
List<Holding> buildHoldings(Iterable<Position> positions, {required double defaultAlert}) {
  final byTicker = <String, List<Position>>{};
  for (final p in positions.where((p) => p.isOpen)) {
    byTicker.putIfAbsent(p.ticker, () => []).add(p);
  }
  final list = [
    for (final lots in byTicker.values)
      Holding(lots..sort((a, b) => a.buyDate.compareTo(b.buyDate)), defaultAlert: defaultAlert),
  ];
  list.sort((a, b) => (b.gainPercent ?? -1e9).compareTo(a.gainPercent ?? -1e9));
  return list;
}
