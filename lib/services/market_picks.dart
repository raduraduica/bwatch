import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

enum PickRisk { lower, medium, higher, unknown }

/// One stock analysts rate as a buy, with their average 12-month price target.
class MarketPick {
  MarketPick({
    required this.ticker,
    required this.name,
    required this.currency,
    required this.price,
    required this.target,
    required this.analysts,
    required this.rating,
    this.beta,
  });

  final String ticker;
  final String name;
  final String currency;
  final double price;

  /// Mean analyst price target for the next 12 months.
  final double target;
  final int analysts;

  /// Yahoo's recommendation key: strong_buy, buy, hold, ...
  final String rating;
  final double? beta;

  /// Expected return to the analysts' target, in percent.
  double get expectedReturn => (target / price - 1) * 100;

  /// Risk from how strongly the stock moves with the market (beta).
  PickRisk get risk => switch (beta) {
        null => PickRisk.unknown,
        final b when b < 0.8 => PickRisk.lower,
        final b when b < 1.3 => PickRisk.medium,
        _ => PickRisk.higher,
      };

  String get ratingLabel => rating == 'strong_buy' ? 'Strong buy' : 'Buy';

  static MarketPick? fromSummary(String ticker, Map<String, dynamic> r) {
    double? raw(Map? m, String k) => ((m?[k] as Map?)?['raw'] as num?)?.toDouble();
    final f = r['financialData'] as Map?;
    final price = raw(f, 'currentPrice') ?? raw(r['price'] as Map?, 'regularMarketPrice');
    final target = raw(f, 'targetMeanPrice');
    final analysts = raw(f, 'numberOfAnalystOpinions')?.toInt() ?? 0;
    final rating = (f?['recommendationKey'] as String?) ?? '';
    if (price == null || price <= 0 || target == null) return null;
    final p = r['price'] as Map?;
    return MarketPick(
      ticker: ticker,
      name: cleanName((p?['longName'] ?? p?['shortName'] ?? ticker).toString()),
      currency: (p?['currency'] ?? f?['financialCurrency'] ?? 'USD') as String,
      price: price,
      target: target,
      analysts: analysts,
      rating: rating,
      beta: raw(r['summaryDetail'] as Map?, 'beta') ?? raw(r['defaultKeyStatistics'] as Map?, 'beta'),
    );
  }

  /// "Booking Holdings Inc. Common Stock" -> "Booking Holdings".
  static String cleanName(String n) {
    final suffix = RegExp(
        r'[,.]?\s+(Inc\.?|Incorporated|Corporation|Corp\.?|Company|Co\.?|Limited|Ltd\.?|N\.V\.|AG|SE|S\.A\.|plc|PLC|'
        r'Holding|Common Stock|Class [A-C]|Common Shares|I)$',
        caseSensitive: false);
    var out = n.trim();
    for (var prev = ''; prev != out;) {
      prev = out;
      out = out.replaceFirst(suffix, '').trim();
    }
    return out.isEmpty ? n : out;
  }

  /// Buy-rated by enough analysts, with upside to the target, best first.
  static List<MarketPick> rank(Iterable<MarketPick> all, {int minAnalysts = 5, int limit = 20}) {
    final good = all
        .where((p) => (p.rating == 'buy' || p.rating == 'strong_buy') && p.analysts >= minAnalysts && p.expectedReturn > 0)
        .toList()
      ..sort((a, b) => b.expectedReturn.compareTo(a.expectedReturn));
    return good.take(limit).toList();
  }
}

/// Large US and European stocks to rank; the user's watchlist is added.
const marketUniverse = [
  'MSFT', 'NVDA', 'AMZN', 'AVGO', 'AMD', 'MA', 'PLTR', 'ORCL', 'ANET', 'GOOGL', 'META', 'AAPL', 'TSLA', 'V',
  'JPM', 'LLY', 'UNH', 'NFLX', 'CRM', 'ADBE', 'NOW', 'UBER', 'SHOP', 'INTU', 'QCOM', 'TSM', 'MU', 'PANW',
  'CRWD', 'COST', 'WMT', 'HD', 'BKNG', 'ISRG', 'AMAT', 'LRCX', 'KLAC', 'SNPS', 'CDNS', 'MELI', 'SPOT',
  'ABNB', 'DDOG', 'NET', 'GS', 'XOM', 'NVO', 'ASML.AS', 'SAP.DE', 'RHM.DE', 'SIE.DE', 'MC.PA', 'AIR.PA',
];

/// Analyst ratings and price targets from Yahoo Finance's quote summary.
/// That endpoint needs a session cookie and a "crumb" token, fetched once.
class MarketPicksService {
  MarketPicksService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _ua = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15';
  String? _cookie;
  String? _crumb;

  Future<void> _session() async {
    final r = await _client.get(Uri.parse('https://fc.yahoo.com'), headers: {'User-Agent': _ua}).timeout(
          const Duration(seconds: 20),
        );
    final setCookie = r.headers['set-cookie'] ?? '';
    final a3 = RegExp(r'(A3=[^;]+)').firstMatch(setCookie)?.group(1);
    if (a3 == null) throw Exception('Yahoo Finance did not start a session');
    _cookie = a3;
    final c = await _client.get(
      Uri.parse('https://query2.finance.yahoo.com/v1/test/getcrumb'),
      headers: {'User-Agent': _ua, 'Cookie': a3},
    ).timeout(const Duration(seconds: 20));
    if (c.statusCode != 200 || c.body.isEmpty || c.body.contains('<')) {
      throw Exception('Yahoo Finance refused the session (HTTP ${c.statusCode})');
    }
    _crumb = c.body.trim();
  }

  /// Yahoo's quote summary of [ticker] with the given comma-separated
  /// [modules], or null when Yahoo has no data for it.
  Future<Map<String, dynamic>?> quoteSummary(String ticker, String modules, {bool retry = true}) async {
    if (_crumb == null) await _session();
    final uri = Uri.parse('https://query2.finance.yahoo.com/v10/finance/quoteSummary/${Uri.encodeComponent(ticker)}'
        '?modules=$modules&crumb=${Uri.encodeQueryComponent(_crumb!)}');
    final r = await _client.get(uri, headers: {'User-Agent': _ua, 'Cookie': _cookie!}).timeout(
          const Duration(seconds: 20),
        );
    if (r.statusCode == 401 && retry) {
      _crumb = null;
      return quoteSummary(ticker, modules, retry: false);
    }
    if (r.statusCode != 200) return null;
    final result = ((jsonDecode(r.body) as Map)['quoteSummary'] as Map?)?['result'] as List?;
    if (result == null || result.isEmpty) return null;
    return Map<String, dynamic>.from(result.first as Map);
  }

  Future<MarketPick?> _one(String ticker) async {
    final r = await quoteSummary(ticker, 'financialData,price,summaryDetail,defaultKeyStatistics');
    return r == null ? null : MarketPick.fromSummary(ticker, r);
  }

  /// Fetches every ticker (a few at a time) and returns the ranked picks.
  Future<List<MarketPick>> load(Iterable<String> tickers) async {
    final list = tickers.toSet().toList();
    final out = <MarketPick>[];
    var failures = 0;
    for (var i = 0; i < list.length; i += 6) {
      final batch = list.skip(i).take(6);
      final got = await Future.wait(batch.map((t) => _one(t).catchError((Object _) {
            failures++;
            return null;
          })));
      out.addAll(got.whereType<MarketPick>());
    }
    if (out.isEmpty && failures > 0) throw Exception('Could not load analyst data from Yahoo Finance');
    return MarketPick.rank(out);
  }
}
