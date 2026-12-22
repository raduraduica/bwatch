import 'dart:convert';

import 'package:http/http.dart' as http;

import 'market_picks.dart';

/// One match of a stock search.
class SearchHit {
  SearchHit({required this.symbol, required this.name, this.exchange = '', this.type = '', this.sector = ''});

  final String symbol;
  final String name;
  final String exchange;

  /// "Equity", "ETF", ...
  final String type;
  final String sector;

  static List<SearchHit> parse(Map<String, dynamic> body) {
    const kinds = {'EQUITY', 'ETF', 'MUTUALFUND', 'INDEX', 'CRYPTOCURRENCY'};
    return [
      for (final q in ((body['quotes'] as List?) ?? const []).whereType<Map>())
        if (q['symbol'] is String && kinds.contains(q['quoteType']))
          SearchHit(
            symbol: q['symbol'] as String,
            name: MarketPick.cleanName(((q['longname'] ?? q['shortname'] ?? q['symbol']) as String).trim()),
            exchange: (q['exchDisp'] ?? '') as String,
            type: (q['typeDisp'] ?? '') as String,
            sector: (q['sectorDisp'] ?? q['sector'] ?? '') as String,
          ),
    ];
  }
}

/// Everything the Research page shows about one stock, from Yahoo Finance.
class StockProfile {
  StockProfile({
    required this.symbol,
    required this.name,
    required this.currency,
    required this.price,
    this.exchange = '',
    this.type = '',
    this.changePercent,
    this.marketCap,
    this.trailingPE,
    this.forwardPE,
    this.eps,
    this.dividendYield,
    this.beta,
    this.low52,
    this.high52,
    this.profitMargin,
    this.revenueGrowth,
    this.debtToEquity,
    this.targetMean,
    this.targetLow,
    this.targetHigh,
    this.analysts = 0,
    this.rating = '',
    this.trend,
    this.sector = '',
    this.industry = '',
    this.employees,
    this.website = '',
    this.summary = '',
  });

  final String symbol;
  final String name;
  final String currency;
  final double price;
  final String exchange;
  final String type;

  /// Today's change, in percent.
  final double? changePercent;
  final double? marketCap;
  final double? trailingPE;
  final double? forwardPE;
  final double? eps;

  /// In percent (0.73 means 0.73%).
  final double? dividendYield;
  final double? beta;
  final double? low52;
  final double? high52;

  /// In percent.
  final double? profitMargin;

  /// Year-on-year, in percent.
  final double? revenueGrowth;
  final double? debtToEquity;
  final double? targetMean;
  final double? targetLow;
  final double? targetHigh;
  final int analysts;

  /// Yahoo's recommendation key: strong_buy, buy, hold, underperform, sell.
  final String rating;

  /// This month's analyst counts: strong buy, buy, hold, sell, strong sell.
  final List<int>? trend;
  final String sector;
  final String industry;
  final int? employees;
  final String website;
  final String summary;

  /// Return to the analysts' mean target, in percent.
  double? get upside => targetMean == null || price == 0 ? null : (targetMean! / price - 1) * 100;

  String get ratingLabel => switch (rating) {
        'strong_buy' => 'Strong buy',
        'buy' => 'Buy',
        'hold' => 'Hold',
        'underperform' => 'Underperform',
        'sell' => 'Sell',
        'none' || '' => 'No rating',
        _ => rating,
      };

  factory StockProfile.fromSummary(String symbol, Map<String, dynamic> r) {
    double? raw(String module, String k) => (((r[module] as Map?)?[k] as Map?)?['raw'] as num?)?.toDouble();
    String str(String module, String k) => ((r[module] as Map?)?[k] ?? '').toString();

    var currency = str('price', 'currency');
    if (currency.isEmpty) currency = str('summaryDetail', 'currency');
    if (currency.isEmpty) currency = 'USD';
    // London listings are quoted in pence; show pounds like the rest of the app.
    var scale = 1.0;
    if (currency == 'GBp' || currency == 'GBX') {
      currency = 'GBP';
      scale = 0.01;
    }
    double? px(double? v) => v == null ? null : v * scale;
    double? pct(double? v) => v == null ? null : v * 100;

    final price = px(raw('price', 'regularMarketPrice') ?? raw('financialData', 'currentPrice'));
    if (price == null) throw Exception('No price for $symbol');

    final t = ((r['recommendationTrend'] as Map?)?['trend'] as List?)?.whereType<Map>().firstOrNull;
    List<int>? trend;
    if (t != null) {
      trend = [for (final k in ['strongBuy', 'buy', 'hold', 'sell', 'strongSell']) (t[k] as num?)?.toInt() ?? 0];
      if (trend.every((n) => n == 0)) trend = null;
    }

    final name = str('price', 'longName').isNotEmpty ? str('price', 'longName') : str('price', 'shortName');
    return StockProfile(
      symbol: symbol,
      name: MarketPick.cleanName(name.isEmpty ? symbol : name),
      currency: currency,
      price: price,
      exchange: str('price', 'exchangeName'),
      type: str('price', 'quoteType'),
      changePercent: pct(raw('price', 'regularMarketChangePercent')),
      marketCap: raw('summaryDetail', 'marketCap') ?? raw('price', 'marketCap'),
      trailingPE: raw('summaryDetail', 'trailingPE'),
      forwardPE: raw('summaryDetail', 'forwardPE') ?? raw('defaultKeyStatistics', 'forwardPE'),
      eps: raw('defaultKeyStatistics', 'trailingEps'),
      dividendYield: pct(raw('summaryDetail', 'dividendYield')),
      beta: raw('summaryDetail', 'beta') ?? raw('defaultKeyStatistics', 'beta'),
      low52: px(raw('summaryDetail', 'fiftyTwoWeekLow')),
      high52: px(raw('summaryDetail', 'fiftyTwoWeekHigh')),
      profitMargin: pct(raw('financialData', 'profitMargins')),
      revenueGrowth: pct(raw('financialData', 'revenueGrowth')),
      debtToEquity: raw('financialData', 'debtToEquity'),
      targetMean: px(raw('financialData', 'targetMeanPrice')),
      targetLow: px(raw('financialData', 'targetLowPrice')),
      targetHigh: px(raw('financialData', 'targetHighPrice')),
      analysts: raw('financialData', 'numberOfAnalystOpinions')?.toInt() ?? 0,
      rating: str('financialData', 'recommendationKey'),
      trend: trend,
      sector: str('assetProfile', 'sectorDisp').isNotEmpty ? str('assetProfile', 'sectorDisp') : str('assetProfile', 'sector'),
      industry:
          str('assetProfile', 'industryDisp').isNotEmpty ? str('assetProfile', 'industryDisp') : str('assetProfile', 'industry'),
      employees: ((r['assetProfile'] as Map?)?['fullTimeEmployees'] as num?)?.toInt(),
      website: str('assetProfile', 'website'),
      summary: str('assetProfile', 'longBusinessSummary'),
    );
  }

  /// Plain facts for the AI prompt.
  Map<String, dynamic> toFacts() => {
        'symbol': symbol,
        'name': name,
        'exchange': exchange,
        'currency': currency,
        'price': price,
        'change_today_percent': changePercent,
        'market_cap': marketCap,
        'pe_trailing': trailingPE,
        'pe_forward': forwardPE,
        'eps_trailing': eps,
        'dividend_yield_percent': dividendYield,
        'beta': beta,
        '52_week_low': low52,
        '52_week_high': high52,
        'profit_margin_percent': profitMargin,
        'revenue_growth_percent': revenueGrowth,
        'debt_to_equity': debtToEquity,
        'analyst_target_mean': targetMean,
        'analyst_target_low': targetLow,
        'analyst_target_high': targetHigh,
        'analysts': analysts,
        'analyst_rating': rating,
        'sector': sector,
        'industry': industry,
      }..removeWhere((_, v) => v == null || v == '');
}

enum ChartRange {
  month('1M', '1mo', '1d'),
  halfYear('6M', '6mo', '1d'),
  year('1Y', '1y', '1d'),
  fiveYears('5Y', '5y', '1wk');

  const ChartRange(this.label, this.range, this.interval);
  final String label;
  final String range;
  final String interval;
}

typedef ChartPoint = ({DateTime time, double close});

/// Stock search, details and price history from Yahoo Finance.
class StockResearchService {
  StockResearchService({MarketPicksService? yahoo, http.Client? client})
      : _yahoo = yahoo ?? MarketPicksService(),
        _client = client ?? http.Client();

  final MarketPicksService _yahoo;
  final http.Client _client;
  static const _headers = {'User-Agent': 'Mozilla/5.0 (Macintosh) bwatch/1.0', 'Accept': 'application/json'};

  /// Stocks and funds whose name or ticker matches [query].
  Future<List<SearchHit>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final uri = Uri.parse('https://query2.finance.yahoo.com/v1/finance/search'
        '?q=${Uri.encodeQueryComponent(q)}&quotesCount=12&newsCount=0&listsCount=0');
    final r = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('Search failed (HTTP ${r.statusCode})');
    return SearchHit.parse(jsonDecode(r.body) as Map<String, dynamic>);
  }

  Future<StockProfile> profile(String symbol) async {
    final r = await _yahoo.quoteSummary(
        symbol, 'price,summaryDetail,financialData,defaultKeyStatistics,assetProfile,recommendationTrend');
    if (r == null) throw Exception('Yahoo Finance has no data for $symbol');
    return StockProfile.fromSummary(symbol, r);
  }

  Future<List<ChartPoint>> chart(String symbol, ChartRange range) async {
    final uri = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(symbol)}'
        '?range=${range.range}&interval=${range.interval}');
    final r = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('No price history for $symbol');
    return parseChart(jsonDecode(r.body) as Map<String, dynamic>);
  }

  static List<ChartPoint> parseChart(Map<String, dynamic> body) {
    final res = ((body['chart'] as Map?)?['result'] as List?)?.firstOrNull as Map?;
    if (res == null) return [];
    final times = (res['timestamp'] as List?) ?? const [];
    final closes = ((((res['indicators'] as Map?)?['quote'] as List?)?.firstOrNull as Map?)?['close'] as List?) ?? const [];
    final cur = ((res['meta'] as Map?)?['currency'] ?? '') as String;
    final scale = cur == 'GBp' || cur == 'GBX' ? 0.01 : 1.0;
    return [
      for (var i = 0; i < times.length && i < closes.length; i++)
        if (closes[i] is num && times[i] is num)
          (
            time: DateTime.fromMillisecondsSinceEpoch((times[i] as num).toInt() * 1000),
            close: (closes[i] as num).toDouble() * scale,
          ),
    ];
  }
}

/// Claude's view of one stock.
class StockAnalysis {
  StockAnalysis({
    required this.symbol,
    required this.verdict,
    required this.headline,
    required this.summary,
    this.strengths = const [],
    this.risks = const [],
    this.news = const [],
    this.fairValue,
    this.buyBelow,
    this.risk = '',
    this.confidence,
    this.horizon = '',
    this.currency = '',
    this.sources = const [],
    required this.createdAt,
  });

  final String symbol;

  /// BUY, HOLD or SELL.
  final String verdict;
  final String headline;
  final String summary;
  final List<String> strengths;
  final List<String> risks;
  final List<({String date, String title, String impact})> news;
  final double? fairValue;

  /// A price at which buying looks attractive.
  final double? buyBelow;
  final String risk;
  final int? confidence;
  final String horizon;
  final String currency;
  final List<String> sources;
  final DateTime createdAt;

  /// The verdict in words; for a stock you do not own, HOLD and SELL mean "wait" and "avoid".
  String verdictLabel({required bool owned}) => switch (verdict) {
        'BUY' => owned ? 'Buy more' : 'Buy',
        'SELL' => owned ? 'Sell' : 'Avoid',
        _ => owned ? 'Hold' : 'Wait',
      };

  factory StockAnalysis.fromJson(Map<String, dynamic> j) {
    List<String> strings(Object? v) => [for (final e in (v as List?) ?? const []) e.toString()];
    final v = (j['verdict'] ?? 'HOLD').toString().toUpperCase();
    return StockAnalysis(
      symbol: (j['symbol'] ?? '').toString(),
      verdict: const {'BUY', 'HOLD', 'SELL'}.contains(v) ? v : 'HOLD',
      headline: (j['headline'] ?? '').toString(),
      summary: (j['summary'] ?? '').toString(),
      strengths: strings(j['strengths']),
      risks: strings(j['risks']),
      news: [
        for (final n in ((j['recent_news'] ?? j['news']) as List? ?? const []).whereType<Map>())
          (
            date: (n['date'] ?? '').toString(),
            title: (n['title'] ?? '').toString(),
            impact: (n['impact'] ?? 'neutral').toString(),
          ),
      ],
      fairValue: (j['fair_value'] as num?)?.toDouble(),
      buyBelow: (j['buy_below'] as num?)?.toDouble(),
      risk: (j['risk'] ?? '').toString(),
      confidence: (j['confidence'] as num?)?.toInt(),
      horizon: (j['horizon'] ?? '').toString(),
      currency: (j['currency'] ?? '').toString(),
      sources: strings(j['sources']),
      createdAt: DateTime.tryParse((j['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'verdict': verdict,
        'headline': headline,
        'summary': summary,
        'strengths': strengths,
        'risks': risks,
        'recent_news': [for (final n in news) {'date': n.date, 'title': n.title, 'impact': n.impact}],
        'fair_value': fairValue,
        'buy_below': buyBelow,
        'risk': risk,
        'confidence': confidence,
        'horizon': horizon,
        'currency': currency,
        'sources': sources,
        'created_at': createdAt.toIso8601String(),
      };
}
