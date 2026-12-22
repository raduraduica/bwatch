import 'dart:convert';

import 'package:http/http.dart' as http;

class Quote {
  Quote({
    required this.symbol,
    required this.price,
    required this.currency,
    this.previousClose,
    this.name = '',
    this.history = const [],
    this.marketState = '',
  });

  final String symbol;
  final double price;
  final String currency;
  final double? previousClose;
  final String name;

  /// Daily closes for the last month, oldest first.
  final List<double> history;
  final String marketState;
}

/// Market prices from Yahoo Finance's public chart endpoint (no API key).
/// Tickers use Yahoo symbols: AAPL, TSLA, SAP.DE, VUSA.L, BTC-USD ...
class PriceService {
  static const _host = 'https://query1.finance.yahoo.com';
  static const _headers = {'User-Agent': 'Mozilla/5.0 (Macintosh) bwatch/1.0', 'Accept': 'application/json'};

  final Map<String, ({double rate, DateTime at})> _fx = {};

  Future<Quote> quote(String symbol) async {
    final uri = Uri.parse('$_host/v8/finance/chart/${Uri.encodeComponent(symbol)}?interval=1d&range=1mo');
    final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) {
      throw Exception('Unknown ticker $symbol');
    }
    if (res.statusCode != 200) {
      throw Exception('Price for $symbol: HTTP ${res.statusCode}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final chart = body['chart'] as Map<String, dynamic>;
    final results = chart['result'] as List?;
    if (results == null || results.isEmpty) {
      final err = chart['error'];
      throw Exception('Unknown ticker $symbol${err is Map ? ': ${err['description']}' : ''}');
    }
    final r = results.first as Map<String, dynamic>;
    final meta = r['meta'] as Map<String, dynamic>;
    final closes = (((r['indicators'] as Map?)?['quote'] as List?)?.firstOrNull as Map?)?['close'] as List?;
    var currency = (meta['currency'] ?? 'USD') as String;
    // London listings are quoted in pence ("GBp"); report pounds instead.
    var scale = 1.0;
    if (currency == 'GBp' || currency == 'GBX') {
      currency = 'GBP';
      scale = 0.01;
    }
    // With range=1mo, Yahoo's chartPreviousClose is the close before the whole
    // month. Yesterday's close is the second-to-last daily bar.
    final dailyCloses = closes?.whereType<num>().map((e) => e.toDouble()).toList() ?? const <double>[];
    final prev = (meta['previousClose'] as num?)?.toDouble() ??
        (dailyCloses.length >= 2 ? dailyCloses[dailyCloses.length - 2] : (meta['chartPreviousClose'] as num?)?.toDouble());
    return Quote(
      symbol: symbol,
      price: (meta['regularMarketPrice'] as num).toDouble() * scale,
      currency: currency,
      previousClose: prev == null ? null : prev * scale,
      name: (meta['longName'] ?? meta['shortName'] ?? '') as String,
      history: dailyCloses.map((e) => e * scale).toList(),
      marketState: (meta['marketState'] ?? '') as String,
    );
  }

  /// How many [to] one [from] buys. Cached for 30 minutes.
  Future<double> fxRate(String from, String to) async {
    if (from == to) return 1;
    final key = '$from$to';
    final cached = _fx[key];
    if (cached != null && DateTime.now().difference(cached.at).inMinutes < 30) return cached.rate;
    final q = await quote('$key=X');
    _fx[key] = (rate: q.price, at: DateTime.now());
    return q.price;
  }
}
