/// One lot of shares: bought once, possibly sold later.
class Position {
  Position({
    required this.id,
    required this.ticker,
    this.name = '',
    required this.quantity,
    required this.buyPrice,
    required this.buyDate,
    this.currency = 'USD',
    this.sellPrice,
    this.sellDate,
    this.alertPercent,
    this.currentPrice,
    this.previousClose,
    this.lastUpdated,
    this.alerted = false,
    this.notes = '',
    this.source = 'manual',
  });

  final String id;
  String ticker;
  String name;
  double quantity;
  double buyPrice;
  DateTime buyDate;
  String currency;
  double? sellPrice;
  DateTime? sellDate;

  /// Overrides the global alert threshold for this lot when set.
  double? alertPercent;

  double? currentPrice;
  double? previousClose;
  DateTime? lastUpdated;

  /// True once the sell alert fired, so it does not repeat every refresh.
  bool alerted;
  String notes;
  String source;

  bool get isOpen => sellDate == null;

  double get cost => quantity * buyPrice;

  /// Price used for value: the sell price once closed, the market price while open.
  double? get markPrice => isOpen ? currentPrice : sellPrice;

  double? get value => markPrice == null ? null : markPrice! * quantity;

  double? get gain => value == null ? null : value! - cost;

  double? get gainPercent =>
      markPrice == null || buyPrice == 0 ? null : (markPrice! - buyPrice) / buyPrice * 100;

  double? get dayChangePercent => currentPrice == null || previousClose == null || previousClose == 0
      ? null
      : (currentPrice! - previousClose!) / previousClose! * 100;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ticker': ticker,
        'name': name,
        'quantity': quantity,
        'buyPrice': buyPrice,
        'buyDate': buyDate.toIso8601String(),
        'currency': currency,
        'sellPrice': sellPrice,
        'sellDate': sellDate?.toIso8601String(),
        'alertPercent': alertPercent,
        'currentPrice': currentPrice,
        'previousClose': previousClose,
        'lastUpdated': lastUpdated?.toIso8601String(),
        'alerted': alerted,
        'notes': notes,
        'source': source,
      };

  factory Position.fromJson(Map<String, dynamic> j) => Position(
        id: j['id'] as String,
        ticker: j['ticker'] as String,
        name: (j['name'] ?? '') as String,
        quantity: (j['quantity'] as num).toDouble(),
        buyPrice: (j['buyPrice'] as num).toDouble(),
        buyDate: DateTime.parse(j['buyDate'] as String),
        currency: (j['currency'] ?? 'USD') as String,
        sellPrice: (j['sellPrice'] as num?)?.toDouble(),
        sellDate: j['sellDate'] == null ? null : DateTime.parse(j['sellDate'] as String),
        alertPercent: (j['alertPercent'] as num?)?.toDouble(),
        currentPrice: (j['currentPrice'] as num?)?.toDouble(),
        previousClose: (j['previousClose'] as num?)?.toDouble(),
        lastUpdated: j['lastUpdated'] == null ? null : DateTime.parse(j['lastUpdated'] as String),
        alerted: (j['alerted'] ?? false) as bool,
        notes: (j['notes'] ?? '') as String,
        source: (j['source'] ?? 'manual') as String,
      );
}

class Suggestion {
  Suggestion({
    required this.ticker,
    required this.name,
    required this.action,
    required this.rationale,
    required this.risk,
    required this.confidence,
    this.targetPrice,
    this.horizon = '',
  });

  final String ticker;
  final String name;

  /// BUY, SELL or HOLD.
  final String action;
  final String rationale;
  final String risk;
  final int confidence;
  final double? targetPrice;
  final String horizon;

  factory Suggestion.fromJson(Map<String, dynamic> j) => Suggestion(
        ticker: (j['ticker'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        action: (j['action'] ?? 'HOLD').toString().toUpperCase(),
        rationale: (j['rationale'] ?? '').toString(),
        risk: (j['risk'] ?? '').toString(),
        confidence: (j['confidence'] as num?)?.round() ?? 0,
        targetPrice: (j['target_price'] as num?)?.toDouble(),
        horizon: (j['horizon'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'name': name,
        'action': action,
        'rationale': rationale,
        'risk': risk,
        'confidence': confidence,
        'target_price': targetPrice,
        'horizon': horizon,
      };
}

class Advice {
  Advice({required this.summary, required this.suggestions, required this.createdAt, this.sources = const []});

  final String summary;
  final List<Suggestion> suggestions;
  final DateTime createdAt;
  final List<String> sources;

  Map<String, dynamic> toJson() => {
        'summary': summary,
        'suggestions': suggestions.map((s) => s.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'sources': sources,
      };

  factory Advice.fromJson(Map<String, dynamic> j) => Advice(
        summary: (j['summary'] ?? '') as String,
        suggestions: ((j['suggestions'] ?? []) as List)
            .map((e) => Suggestion.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        createdAt: DateTime.parse(j['createdAt'] as String),
        sources: ((j['sources'] ?? []) as List).map((e) => e.toString()).toList(),
      );
}

/// Trade details read from a screenshot. Any field may be missing.
class ExtractedTrade {
  ExtractedTrade({this.ticker, this.name, this.side, this.quantity, this.price, this.currency, this.date, this.total});
  final String? ticker;
  final String? name;

  /// BUY or SELL.
  final String? side;
  final double? quantity;
  final double? price;
  final String? currency;
  final DateTime? date;

  /// Amount paid or received, fees included.
  final double? total;

  bool get isBuy => side == 'BUY';
  bool get isSell => side == 'SELL';

  factory ExtractedTrade.fromJson(Map<String, dynamic> j) => ExtractedTrade(
        ticker: (j['ticker'] as String?)?.trim().toUpperCase(),
        name: j['name'] as String?,
        side: (j['side'] as String?)?.toUpperCase(),
        quantity: (j['quantity'] as num?)?.toDouble(),
        price: (j['price_per_share'] as num?)?.toDouble(),
        currency: (j['currency'] as String?)?.toUpperCase(),
        date: j['date'] == null ? null : DateTime.tryParse(j['date'] as String),
        total: (j['total_amount'] as num?)?.toDouble().abs(),
      );
}
