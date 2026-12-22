import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/position.dart';
import 'holdings.dart';
import 'stock_research.dart';

class AdvisorException implements Exception {
  AdvisorException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Asks Claude for buy/sell/hold ideas. Claude reads the portfolio and searches
/// the web for current market news before answering.
///
/// There is no official Anthropic SDK for Dart, so this calls the Messages API
/// over HTTP.
class AiAdvisor {
  AiAdvisor(this.apiKey);

  final String apiKey;

  static const model = 'claude-opus-5-5';
  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  static const _system = '''
You are a careful equity research assistant inside a personal portfolio app.
The user is a retail investor. You do not execute trades; you give ideas the user will check themselves.

Before answering, use web search to check today's market situation and recent news for the holdings and any ticker you propose.
Base every claim about prices or news on what you found, and say when information is uncertain or stale.

Reply with one JSON object and nothing else, in this shape:
{
  "market_summary": "3-5 sentences on the current market situation relevant to this portfolio",
  "suggestions": [
    {
      "ticker": "Yahoo Finance symbol, e.g. AAPL or SAP.DE",
      "name": "company or fund name",
      "action": "BUY" | "SELL" | "HOLD",
      "rationale": "2-4 sentences, specific, citing what you found",
      "risk": "low" | "medium" | "high",
      "confidence": 0-100,
      "target_price": number or null (in the ticker's trading currency),
      "horizon": "e.g. 3-6 months"
    }
  ]
}

Give 3 to 6 new BUY ideas that fit the budget and risk profile, diversified across sectors,
plus a SELL or HOLD entry for each current holding that deserves comment.
Never invent tickers; only use symbols you have confirmed exist.''';

  Future<Advice> advise({
    required List<Holding> open,
    required String baseCurrency,
    required double budget,
    required String riskProfile,
    required String watchlist,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw AdvisorException('Add your Anthropic API key in Settings to use AI suggestions.');
    }

    final holdings = open
        .map((h) => {
              'ticker': h.ticker,
              'shares': h.quantity,
              'average_buy_price': double.parse(h.averagePrice.toStringAsFixed(4)),
              'purchases': h.lots.length,
              'first_bought': h.firstBuy.toIso8601String().substring(0, 10),
              'currency': h.currency,
              'current_price': h.currentPrice,
              'gain_percent': h.gainPercent == null ? null : double.parse(h.gainPercent!.toStringAsFixed(2)),
            })
        .toList();

    final userText = '''
Today is ${DateTime.now().toIso8601String().substring(0, 10)}.
Base currency: $baseCurrency. Budget for new purchases: ${budget.toStringAsFixed(0)} $baseCurrency.
Risk profile: $riskProfile.
${watchlist.trim().isEmpty ? '' : 'Tickers I am curious about: ${watchlist.trim()}\n'}
Current holdings (JSON):
${const JsonEncoder.withIndent('  ').convert(holdings)}''';

    final messages = <Map<String, dynamic>>[
      {'role': 'user', 'content': userText},
    ];

    // Server-side web search can pause a long turn (stop_reason "pause_turn");
    // sending the partial reply back lets Claude continue where it stopped.
    Map<String, dynamic> response = {};
    for (var i = 0; i < 4; i++) {
      response = await _send({
        'model': model,
        'max_tokens': 16000,
        'thinking': {'type': 'adaptive'},
        'output_config': {'effort': 'high'},
        'fallbacks': 'default',
        'system': _system,
        'tools': [
          {'type': 'web_search_20260318', 'name': 'web_search', 'max_uses': 8},
        ],
        'messages': messages,
      });
      if (response['stop_reason'] != 'pause_turn') break;
      messages.add({'role': 'assistant', 'content': response['content']});
    }

    final stop = response['stop_reason'];
    if (stop == 'refusal') {
      final details = response['stop_details'];
      throw AdvisorException('Claude declined this request${details is Map && details['explanation'] != null ? ': ${details['explanation']}' : '.'}');
    }
    if (stop == 'max_tokens') {
      throw AdvisorException('The answer was cut off. Try again with fewer holdings or a narrower watchlist.');
    }

    final content = (response['content'] as List?) ?? const [];
    final text = content
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text'] as String)
        .join();
    final sources = <String>{};
    for (final b in content.whereType<Map>()) {
      for (final c in (b['citations'] as List?) ?? const []) {
        if (c is Map && c['url'] is String) sources.add(c['url'] as String);
      }
    }

    final json = _extractJson(text);
    if (json == null) {
      throw AdvisorException('Could not read the AI answer. Please try again.');
    }
    return Advice(
      summary: (json['market_summary'] ?? '').toString(),
      suggestions: ((json['suggestions'] ?? []) as List)
          .whereType<Map>()
          .map((e) => Suggestion.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      createdAt: DateTime.now(),
      sources: sources.take(12).toList(),
    );
  }

  static const _stockSystem = '''
You are a careful equity research assistant inside a personal portfolio app.
The user is a retail investor looking at one stock. You do not execute trades; you give a view they will check themselves.

You get the stock's current figures from Yahoo Finance. Use web search to check the latest news, earnings and
guidance for this company before answering. Base every claim on the figures given or on what you found, and say
when something is uncertain.

Reply with one JSON object and nothing else, in this shape:
{
  "verdict": "BUY" | "HOLD" | "SELL",
  "headline": "one sentence with the main conclusion",
  "summary": "4-6 sentences: business quality, valuation versus peers and history, momentum, what matters next",
  "strengths": ["3-5 short, specific points"],
  "risks": ["3-5 short, specific points"],
  "recent_news": [{"date": "YYYY-MM-DD", "title": "short headline", "impact": "positive" | "negative" | "neutral"}],
  "fair_value": number or null (your estimate per share, in the stock's trading currency),
  "buy_below": number or null (a price per share at which buying would be attractive, in the trading currency),
  "risk": "low" | "medium" | "high",
  "confidence": 0-100,
  "horizon": "e.g. 6-12 months"
}

For someone who does not own the stock, HOLD means "wait for a better price" and SELL means "avoid".
Give at most 4 news items, newest first.''';

  /// Analyzes one stock: figures from Yahoo plus Claude's web search for news.
  Future<StockAnalysis> analyzeStock({
    required StockProfile profile,
    Holding? holding,
    required String riskProfile,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw AdvisorException('Add your Anthropic API key in Settings to use the AI analysis.');
    }
    final owned = holding == null
        ? 'I do not own this stock.'
        : 'I own ${holding.quantity} shares at an average price of ${holding.averagePrice.toStringAsFixed(2)} '
            '${holding.currency}, first bought ${holding.firstBuy.toIso8601String().substring(0, 10)}.';
    final userText = '''
Today is ${DateTime.now().toIso8601String().substring(0, 10)}. My risk profile: $riskProfile.
$owned

Analyze ${profile.name} (${profile.symbol}). Current figures (JSON):
${const JsonEncoder.withIndent('  ').convert(profile.toFacts())}''';

    final messages = <Map<String, dynamic>>[
      {'role': 'user', 'content': userText},
    ];
    Map<String, dynamic> response = {};
    for (var i = 0; i < 4; i++) {
      response = await _send({
        'model': model,
        'max_tokens': 12000,
        'thinking': {'type': 'adaptive'},
        'output_config': {'effort': 'medium'},
        'fallbacks': 'default',
        'system': _stockSystem,
        'tools': [
          {'type': 'web_search_20260318', 'name': 'web_search', 'max_uses': 5},
        ],
        'messages': messages,
      });
      if (response['stop_reason'] != 'pause_turn') break;
      messages.add({'role': 'assistant', 'content': response['content']});
    }
    if (response['stop_reason'] == 'refusal') throw AdvisorException('Claude declined to analyze this stock.');
    if (response['stop_reason'] == 'max_tokens') throw AdvisorException('The analysis was cut off. Please try again.');

    final content = (response['content'] as List?) ?? const [];
    final text = content.whereType<Map>().where((b) => b['type'] == 'text').map((b) => b['text'] as String).join();
    final sources = <String>{};
    for (final b in content.whereType<Map>()) {
      for (final c in (b['citations'] as List?) ?? const []) {
        if (c is Map && c['url'] is String) sources.add(c['url'] as String);
      }
    }
    final json = _extractJson(text);
    if (json == null) throw AdvisorException('Could not read the AI answer. Please try again.');
    return StockAnalysis.fromJson({
      ...json,
      'symbol': profile.symbol,
      'currency': profile.currency,
      'sources': sources.take(10).toList(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Reads a broker screenshot (an order confirmation or a transaction list)
  /// and returns every trade it shows, oldest first. [png] must be a PNG under 5 MB.
  Future<List<ExtractedTrade>> readTrades(Uint8List png) async {
    if (apiKey.trim().isEmpty) {
      throw AdvisorException('Add your Anthropic API key in Settings to read screenshots.');
    }
    final response = await _send({
      'model': model,
      'max_tokens': 4000,
      'output_config': {'effort': 'low'},
      'fallbacks': 'default',
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {'type': 'base64', 'media_type': 'image/png', 'data': base64Encode(png)},
            },
            {
              'type': 'text',
              'text': '''This is a screenshot from a stock broker app (often Revolut, in any language).
It may show one order or a list of several transactions (buys and sells, possibly of different stocks).
List every buy and sell trade visible. Ignore dividends, deposits, fees and other non-trade rows.

Reply with one JSON object and nothing else:
{"trades": [
  {"ticker": "symbol as shown", "name": "company name or null", "side": "BUY" | "SELL",
   "quantity": number of shares, "price_per_share": number or null, "total_amount": number or null,
   "currency": "3-letter code or null", "date": "YYYY-MM-DDTHH:MM if the time is shown, else YYYY-MM-DD, or null"}
]}

How to read the values:
- Buy/sell words in other languages count: Acheter/Achat = BUY, Vendre/Vente = SELL, Comprar/Kaufen = BUY, Vender/Verkaufen = SELL.
- Numbers may use a decimal comma ("0,1977753" is 0.1977753, "1 234,50" is 1234.50). Keep every decimal of the share count.
- In a Revolut list the line "<shares> action(s) · <price>" gives the shares and the price per share;
  the amount on the right is the total paid or received including fees (put its absolute value in total_amount).
- If only a total and the share count are shown, price_per_share is total / shares.
- Today is ${DateTime.now().toIso8601String().substring(0, 10)}. Resolve "today"/"Aujourd'hui"/"yesterday"/"Hier" from that.
  For a date without a year, use the most recent such date that is not after today.
- Use null for anything not visible; do not guess. Return {"trades": []} if there are no trades.''',
            },
          ],
        },
      ],
    });
    if (response['stop_reason'] == 'refusal') {
      throw AdvisorException('Claude could not read this screenshot.');
    }
    final text = ((response['content'] as List?) ?? const [])
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text'] as String)
        .join();
    final json = _extractJson(text);
    final list = json?['trades'];
    if (list is! List) throw AdvisorException('No trade found in this screenshot.');
    final trades = list
        .whereType<Map>()
        .map((e) => ExtractedTrade.fromJson(Map<String, dynamic>.from(e)))
        .where((t) => t.ticker != null && t.side != null && (t.quantity ?? 0) > 0)
        .toList()
      ..sort((a, b) => (a.date ?? DateTime(9999)).compareTo(b.date ?? DateTime(9999)));
    if (trades.isEmpty) throw AdvisorException('No buy or sell found in this screenshot.');
    return trades;
  }

  Future<Map<String, dynamic>> _send(Map<String, dynamic> requestBody) async {
    final http.Response res;
    try {
      res = await http
          .post(
            _endpoint,
            headers: {
              'content-type': 'application/json',
              'x-api-key': apiKey.trim(),
              'anthropic-version': '2026-10-21',
              // If a safety classifier declines, the API retries on a fallback model.
              'anthropic-beta': 'server-side-fallback-2026-07-01',
            },
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(minutes: 10));
    } catch (e) {
      throw AdvisorException('Could not reach the Anthropic API: $e');
    }

    final body = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode == 200) return body;

    final msg = (body['error'] is Map ? body['error']['message'] : null) ?? res.reasonPhrase;
    switch (res.statusCode) {
      case 401:
        throw AdvisorException('The Anthropic API key was rejected. Check it in Settings.');
      case 429:
        throw AdvisorException('Rate limited by the Anthropic API. Try again in a minute.');
      case 529:
      case 500:
      case 503:
        throw AdvisorException('The Anthropic API is busy right now ($msg). Try again shortly.');
      default:
        throw AdvisorException('Anthropic API error ${res.statusCode}: $msg');
    }
  }

  static Map<String, dynamic>? _extractJson(String text) {
    final fenced = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    final candidate = fenced?.group(1) ?? text;
    final start = candidate.indexOf('{');
    final end = candidate.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      return jsonDecode(candidate.substring(start, end + 1)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
