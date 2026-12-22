import 'package:bwatch/models/followed_stock.dart';
import 'package:bwatch/models/position.dart';
import 'package:bwatch/services/market_picks.dart';
import 'package:bwatch/services/revolut_import.dart';
import 'package:bwatch/services/stock_research.dart';
import 'package:bwatch/services/storage.dart';
import 'package:bwatch/services/trade_plan.dart';
import 'package:bwatch/state/portfolio_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _csv = '''Date,Ticker,Type,Quantity,Price per share,Total Amount,Currency,FX Rate
2024-01-10T14:30:00.000Z,,CASH TOP-UP,,,"USD 1,000",USD,1.09
2024-01-15T14:30:12.345Z,AAPL,BUY - MARKET,5,USD 180.00,USD 900,USD,1.09
2024-02-01T15:00:00.000Z,AAPL,BUY - MARKET,2,USD 190.00,USD 380,USD,1.09
2024-03-01T15:00:00.000Z,AAPL,SELL - MARKET,6,USD 200.00,USD 1200,USD,1.09
2024-03-05T15:00:00.000Z,MSFT,DIVIDEND,,,USD 3,USD,1.09
2024-04-01T15:00:00.000Z,TSLA,SELL - LIMIT,1,USD 170.00,USD 170,USD,1.09
''';

void main() {
  test('research: search hits, stock profile (pence to pounds) and AI analysis are parsed', () {
    final hits = SearchHit.parse({
      'quotes': [
        {'symbol': 'ASML', 'longname': 'ASML Holding N.V.', 'exchDisp': 'NASDAQ', 'quoteType': 'EQUITY', 'typeDisp': 'Equity'},
        {'symbol': 'ASML-OPT', 'quoteType': 'OPTION'},
        {'symbol': 'ASML.AS', 'shortname': 'ASML HOLDING', 'exchDisp': 'Amsterdam', 'quoteType': 'EQUITY'},
      ],
    });
    expect(hits.map((h) => h.symbol), ['ASML', 'ASML.AS']);
    expect(hits.first.name, 'ASML');

    Map<String, dynamic> raw(num v) => {'raw': v};
    final p = StockProfile.fromSummary('VOD.L', {
      'price': {'regularMarketPrice': raw(72.5), 'currency': 'GBp', 'longName': 'Vodafone Group Plc', 'regularMarketChangePercent': raw(0.012)},
      'summaryDetail': {'fiftyTwoWeekLow': raw(60), 'fiftyTwoWeekHigh': raw(80), 'dividendYield': raw(0.1)},
      'financialData': {'targetMeanPrice': raw(87), 'numberOfAnalystOpinions': raw(12), 'recommendationKey': 'buy'},
      'recommendationTrend': {
        'trend': [
          {'period': '0m', 'strongBuy': 2, 'buy': 5, 'hold': 4, 'sell': 1, 'strongSell': 0},
        ],
      },
    });
    expect(p.currency, 'GBP');
    expect(p.price, closeTo(0.725, 1e-9));
    expect(p.targetMean, closeTo(0.87, 1e-9));
    expect(p.upside, closeTo(20, 1e-9));
    expect(p.changePercent, closeTo(1.2, 1e-9));
    expect(p.dividendYield, closeTo(10, 1e-9));
    expect(p.trend, [2, 5, 4, 1, 0]);
    expect(p.ratingLabel, 'Buy');

    final a = StockAnalysis.fromJson({
      'verdict': 'hold',
      'headline': 'Fairly priced',
      'summary': 'S',
      'strengths': ['a'],
      'risks': ['b', 'c'],
      'recent_news': [
        {'date': '2026-12-20', 'title': 'Results', 'impact': 'positive'},
      ],
      'buy_below': 0.65,
    });
    expect(a.verdict, 'HOLD');
    expect(a.verdictLabel(owned: false), 'Wait');
    expect(a.verdictLabel(owned: true), 'Hold');
    final back = StockAnalysis.fromJson(a.toJson());
    expect(back.news.single.title, 'Results');
    expect(back.buyBelow, 0.65);
  });

  test('followed stock: buy alert fires once under the price, re-arms above, and is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final c = PortfolioController(store: _MemoryStore());
    final fired = <String>[];
    c.onBuyAlert = (f) => fired.add(f.ticker);
    c.following = [FollowedStock(ticker: 'MSFT', name: 'Microsoft', currentPrice: 440)];
    expect(c.isFollowed('MSFT'), isTrue);

    await c.setBuyAlert('MSFT', 420);
    expect(fired, isEmpty);
    expect(c.following.first.distancePercent!.toStringAsFixed(1), '4.8');

    c.following.first.currentPrice = 415;
    await c.setBuyAlert('MSFT', 420); // re-evaluates, like a refresh does
    expect(fired, ['MSFT']);
    expect(c.following.first.inBuyZone, isTrue);

    final saved = await FollowedStock.loadAll();
    expect(saved.single.buyBelow, 420);
    expect(saved.single.alerted, isTrue);

    await c.setBuyAlert('MSFT', null);
    expect(c.following.first.inBuyZone, isFalse);
    await c.unfollow('MSFT');
    expect(await FollowedStock.loadAll(), isEmpty);
  });

  test('Revolut import adds buys, closes lots FIFO and is idempotent', () {
    final positions = <Position>[];
    final keys = <String>{};
    final trades = RevolutImporter.parse(_csv);
    expect(trades.length, 4);

    final r = RevolutImporter.apply(trades, positions, keys);
    expect(r.added, 2);
    expect(r.warnings.single, contains('TSLA'));

    final open = positions.where((p) => p.isOpen).toList();
    final closed = positions.where((p) => !p.isOpen).toList();
    expect(open.single.quantity, 1);
    expect(open.single.buyPrice, 190);
    expect(closed.map((p) => p.quantity).fold<double>(0, (a, b) => a + b), 6);
    expect(closed.every((p) => p.sellPrice == 200), isTrue);

    final again = RevolutImporter.apply(RevolutImporter.parse(_csv), positions, keys);
    expect(again.added, 0);
    expect(again.skipped, 4);
    expect(positions.length, 3);
  });

  test('gain is measured against the buy price', () {
    final p = Position(id: '1', ticker: 'X', quantity: 10, buyPrice: 100, buyDate: DateTime(2024), currentPrice: 112);
    expect(p.gainPercent, closeTo(12, 1e-9));
    expect(p.gain, closeTo(120, 1e-9));
  });

  test('rejects files that are not trading statements', () {
    expect(() => RevolutImporter.parse('a,b,c\n1,2,3'), throwsFormatException);
  });

  test('records saved by the older version, with screenshot fields, still load', () {
    final json = Position(id: '1', ticker: 'X', quantity: 1, buyPrice: 1, buyDate: DateTime(2024)).toJson()
      ..['buyScreenshots'] = ['a.png']
      ..['sellScreenshots'] = ['b.png'];
    final p = Position.fromJson(json);
    expect(p.ticker, 'X');
    expect(p.toJson().containsKey('buyScreenshots'), isFalse);
  });

  test('trade read from a screenshot is parsed', () {
    final t = ExtractedTrade.fromJson({
      'ticker': 'aapl', 'side': 'buy', 'quantity': 3, 'price_per_share': 190.5, 'currency': 'usd', 'date': '2026-12-01',
    });
    expect(t.ticker, 'AAPL');
    expect(t.side, 'BUY');
    expect(t.price, 190.5);
    expect(t.date, DateTime(2026, 12, 1));
  });

  // The Revolut "Transactions" screenshot: bought 14 Dec, sold part on 17 Dec.
  final orcl = [
    ExtractedTrade(ticker: 'ORCL', side: 'BUY', quantity: 0.98887651, price: 100.02, total: 99.98, currency: 'USD', date: DateTime(2026, 12, 14)),
    ExtractedTrade(ticker: 'ORCL', side: 'SELL', quantity: 0.1977753, price: 120.29, total: 22.72, currency: 'USD', date: DateTime(2026, 12, 17)),
  ];

  test('a screenshot with a buy and a partial sale is planned as one buy plus one sale', () {
    final plan = TradePlan.from(orcl);
    expect(plan.buy!.quantity, 0.98887651);
    expect(plan.sales.single.quantity, 0.1977753);
    expect(plan.fullySold, isFalse);
    expect(plan.others, isEmpty);
  });

  test('sales dated before the buy are not matched to it', () {
    final plan = TradePlan.from([
      ExtractedTrade(ticker: 'X', side: 'SELL', quantity: 1, price: 5, date: DateTime(2026, 1, 1)),
      ExtractedTrade(ticker: 'X', side: 'BUY', quantity: 1, price: 4, date: DateTime(2026, 2, 1)),
    ]);
    expect(plan.sales, isEmpty);
    expect(plan.others.single.isSell, isTrue);
  });

  test('saving the ORCL purchase with its sale leaves 0.79110121 open and one sold lot', () async {
    final c = PortfolioController(store: _MemoryStore());
    final buy = Position(id: 'b', ticker: 'ORCL', quantity: 0.98887651, buyPrice: 100.02, buyDate: DateTime(2026, 12, 14));
    await c.save(buy, [(price: 120.29, date: DateTime(2026, 12, 17), quantity: 0.1977753)]);

    final open = c.positions.where((p) => p.isOpen).single;
    final sold = c.positions.where((p) => !p.isOpen).single;
    expect(open.quantity, closeTo(0.79110121, 1e-9));
    expect(sold.quantity, 0.1977753);
    expect(sold.buyDate, DateTime(2026, 12, 14));
    expect(sold.sellDate, DateTime(2026, 12, 17));
    expect(sold.gain, closeTo(0.1977753 * (120.29 - 100.02), 1e-9));
  });

  test('three RHM.DE purchases show as one holding; a sale closes the oldest first', () async {
    final c = PortfolioController(store: _MemoryStore());
    for (final (i, q, px, d) in [(1, 2.0, 1500.0, 1), (2, 1.0, 1600.0, 5), (3, 1.0, 1700.0, 9)]) {
      await c.save(
          Position(id: 'r$i', ticker: 'RHM.DE', quantity: q, buyPrice: px, buyDate: DateTime(2026, 12, d), currency: 'EUR')
            ..currentPrice = 1800,
          []);
    }
    await c.save(Position(id: 'o', ticker: 'ORCL', quantity: 1, buyPrice: 100, buyDate: DateTime(2026, 12, 2)), []);

    expect(c.holdings.length, 2);
    final h = c.holdingOf('RHM.DE')!;
    expect(h.lots.length, 3);
    expect(h.quantity, 4);
    expect(h.cost, 6300);
    expect(h.averagePrice, 1575);
    expect(h.value, 7200);
    expect(h.gain, 900);
    expect(h.gainPercent, closeTo(900 / 6300 * 100, 1e-9));

    await c.sellHolding('RHM.DE', quantity: 2.5, price: 1800, date: DateTime(2026, 12, 15));
    final after = c.holdingOf('RHM.DE')!;
    expect(after.quantity, 1.5);
    // The 2 shares at 1500 and half of the 1600 purchase are sold.
    expect(after.cost, 0.5 * 1600 + 1700);
    final sold = c.positions.where((p) => p.ticker == 'RHM.DE' && !p.isOpen).toList();
    expect(sold.fold<double>(0, (a, p) => a + p.quantity), 2.5);
    expect(sold.map((p) => p.buyPrice).toSet(), {1500.0, 1600.0});
  });

  test('analyst picks: parsed from Yahoo, buy-rated only, best expected return first', () {
    Map<String, dynamic> summary(double price, double target, String rec, int n, double beta, String name) => {
          'financialData': {
            'currentPrice': {'raw': price},
            'targetMeanPrice': {'raw': target},
            'recommendationKey': rec,
            'numberOfAnalystOpinions': {'raw': n},
          },
          'price': {'longName': name, 'currency': 'USD'},
          'summaryDetail': {'beta': {'raw': beta}},
        };
    final msft = MarketPick.fromSummary('MSFT', summary(400, 576, 'strong_buy', 54, 1.06, 'Microsoft Corporation'))!;
    expect(msft.name, 'Microsoft');
    expect(msft.expectedReturn, closeTo(44, 1e-9));
    expect(msft.risk, PickRisk.medium);
    final all = [
      msft,
      MarketPick.fromSummary('NVDA', summary(100, 160, 'buy', 58, 2.3, 'NVIDIA Corporation'))!,
      MarketPick.fromSummary('XOM', summary(100, 150, 'hold', 30, 0.5, 'Exxon Mobil Corporation'))!,
      MarketPick.fromSummary('TINY', summary(10, 30, 'buy', 2, 1.0, 'Tiny Inc.'))!,
      MarketPick.fromSummary('DOWN', summary(100, 90, 'buy', 20, 1.0, 'Down Co.'))!,
    ];
    expect(MarketPick.rank(all).map((p) => p.ticker), ['NVDA', 'MSFT']);
    expect(all[1].risk, PickRisk.higher);
    expect(MarketPick.cleanName('Booking Holdings Inc. Common Stock'), 'Booking Holdings');
    expect(MarketPick.cleanName('RHEINMETALL AG I'), 'RHEINMETALL');
    expect(MarketPick.cleanName('ASML Holding N.V.'), 'ASML');
    expect(MarketPick.fromSummary('X', {'financialData': {}}), isNull);
  });

  Future<PortfolioController> orclAfterPartialSale() async {
    final c = PortfolioController(store: _MemoryStore());
    final buy = Position(
        id: 'b', ticker: 'ORCL', quantity: 0.98887651, buyPrice: 100.02,
        buyDate: DateTime(2026, 12, 14, 15, 30));
    await c.save(buy, [(price: 120.29, date: DateTime(2026, 12, 17, 19, 31), quantity: 0.1977753)]);
    return c;
  }

  test('transactions show the full purchase and the partial sale as two lines', () async {
    final c = await orclAfterPartialSale();
    final t = c.trades;
    expect(t.length, 2);
    final sell = t[0], buy = t[1];
    expect(sell.isBuy, isFalse);
    expect(sell.quantity, 0.1977753);
    expect(sell.price, 120.29);
    expect(sell.gain, closeTo(4.0089, 1e-3));
    expect(buy.isBuy, isTrue);
    expect(buy.quantity, closeTo(0.98887651, 1e-12));
    expect(buy.soldQuantity, 0.1977753);
    expect(buy.openQuantity, closeTo(0.79110121, 1e-12));
  });

  test('editing the buy price of a split purchase updates its sold part too', () async {
    final c = await orclAfterPartialSale();
    final open = c.positions.firstWhere((p) => p.isOpen);
    await c.upsert(Position.fromJson(open.toJson()..['buyPrice'] = 101.0));
    expect(c.positions.every((p) => p.buyPrice == 101.0), isTrue);
    expect(c.trades.where((t) => t.isBuy).single.quantity, closeTo(0.98887651, 1e-12));
  });

  test('undoing the sale puts the shares back into the open position', () async {
    final c = await orclAfterPartialSale();
    await c.undoSale(c.positions.where((p) => !p.isOpen).toList());
    expect(c.positions.single.isOpen, isTrue);
    expect(c.positions.single.quantity, closeTo(0.98887651, 1e-12));
  });

  test('a Revolut CSV does not duplicate trades already entered from a screenshot', () async {
    final c = await orclAfterPartialSale();
    const csv = '''Date,Ticker,Type,Quantity,Price per share,Total Amount,Currency,FX Rate
2026-12-14T14:30:05.123Z,ORCL,BUY - MARKET,0.98887651,USD 100.02,USD 99.98,USD,1.05
2026-12-17T18:31:40.000Z,ORCL,SELL - MARKET,0.1977753,USD 120.29,USD 22.72,USD,1.05
2026-12-17T20:00:00.000Z,AAPL,BUY - MARKET,1,USD 250.00,USD 251.07,USD,1.05
''';
    final r = await c.importRevolut(csv);
    expect(r.skipped, 2);
    expect(r.added, 1);
    expect(r.sales, 0);
    expect(c.positions.where((p) => p.ticker == 'ORCL').length, 2);
    expect(c.positions.firstWhere((p) => p.ticker == 'ORCL' && p.isOpen).quantity, closeTo(0.79110121, 1e-9));

    final again = await c.importRevolut(csv);
    expect(again.added + again.sales, 0);
    expect(again.skipped, 3);
  });

  test('dropping the same screenshot twice finds both trades already recorded', () async {
    final c = await orclAfterPartialSale();
    final rows = rowsFromScreenshot(orcl);
    expect(rows.every((r) => r.row != null && c.isRecorded(r.row!)), isTrue);
  });

  test('a screenshot of a new sale closes part of an existing purchase', () async {
    final c = await orclAfterPartialSale();
    final rows = rowsFromScreenshot([
      ExtractedTrade(ticker: 'ORCL', side: 'SELL', quantity: 0.5, price: 125, currency: 'USD', date: DateTime(2026, 12, 18, 10)),
    ]);
    expect(c.isRecorded(rows.single.row!), isFalse);
    final r = await c.addTrades([rows.single.row!]);
    expect(r.sales, 1);
    expect(c.positions.firstWhere((p) => p.isOpen).quantity, closeTo(0.29110121, 1e-9));
    expect(c.trades.where((t) => !t.isBuy).length, 2);
  });

  test('two identical rows in one statement are both imported', () {
    const csv = '''Date,Ticker,Type,Quantity,Price per share,Total Amount,Currency,FX Rate
2026-01-05T10:00:00.000Z,KO,BUY - MARKET,1,USD 60,USD 60,USD,1
2026-01-05T10:05:00.000Z,KO,BUY - MARKET,1,USD 60,USD 60,USD,1
''';
    final positions = <Position>[];
    final r = RevolutImporter.apply(RevolutImporter.parse(csv), positions, <String>{});
    expect(r.added, 2);
  });
}


class _MemoryStore extends PortfolioStore {
  @override
  Future<void> save(List<Position> positions, Set<String> importedKeys, Advice? advice) async {}
}
