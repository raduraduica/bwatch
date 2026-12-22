import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A stock you watch without owning it, with an optional buy alert.
class FollowedStock {
  FollowedStock({
    required this.ticker,
    this.name = '',
    this.currency = 'USD',
    this.buyBelow,
    this.alerted = false,
    this.currentPrice,
    this.previousClose,
  });

  final String ticker;
  String name;
  String currency;

  /// Notify when the price is at or under this (null: no alert).
  double? buyBelow;

  /// True once the alert fired; re-armed when the price climbs back above.
  bool alerted;

  double? currentPrice;
  double? previousClose;

  /// True when the price is at or under the buy price you set.
  bool get inBuyZone => buyBelow != null && currentPrice != null && currentPrice! <= buyBelow!;

  double? get dayChangePercent => currentPrice == null || previousClose == null || previousClose == 0
      ? null
      : (currentPrice! / previousClose! - 1) * 100;

  /// How far the price still has to fall to reach [buyBelow], in percent (negative: already under).
  double? get distancePercent =>
      buyBelow == null || currentPrice == null || currentPrice == 0 ? null : (currentPrice! / buyBelow! - 1) * 100;

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'name': name,
        'currency': currency,
        'buyBelow': buyBelow,
        'alerted': alerted,
        'currentPrice': currentPrice,
        'previousClose': previousClose,
      };

  factory FollowedStock.fromJson(Map<String, dynamic> j) => FollowedStock(
        ticker: j['ticker'] as String,
        name: (j['name'] ?? '') as String,
        currency: (j['currency'] ?? 'USD') as String,
        buyBelow: (j['buyBelow'] as num?)?.toDouble(),
        alerted: (j['alerted'] ?? false) as bool,
        currentPrice: (j['currentPrice'] as num?)?.toDouble(),
        previousClose: (j['previousClose'] as num?)?.toDouble(),
      );

  static const _key = 'following';

  static Future<List<FollowedStock>> loadAll() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => FollowedStock.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveAll(List<FollowedStock> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(list.map((f) => f.toJson()).toList()));
  }
}
