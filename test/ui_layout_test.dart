import 'package:bwatch/main.dart';
import 'package:bwatch/models/followed_stock.dart';
import 'package:bwatch/models/position.dart';
import 'package:bwatch/services/desktop_shell.dart';
import 'package:bwatch/services/market_picks.dart';
import 'package:bwatch/services/stock_research.dart';
import 'package:bwatch/services/storage.dart';
import 'package:bwatch/state/portfolio_controller.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeResearch extends StockResearchService {
  @override
  Future<List<SearchHit>> search(String query) async => [
        SearchHit(symbol: 'NVDA', name: 'NVIDIA', exchange: 'NASDAQ', type: 'Equity', sector: 'Technology'),
        SearchHit(symbol: 'NVD.DE', name: 'NVIDIA', exchange: 'XETRA', type: 'Equity', sector: 'Technology'),
        SearchHit(symbol: 'NVDL', name: 'GraniteShares 2x Long NVDA Daily ETF', exchange: 'NASDAQ', type: 'ETF'),
      ];

  @override
  Future<StockProfile> profile(String symbol) async => StockProfile(
        symbol: symbol, name: 'NVIDIA', currency: 'USD', price: 141.44, exchange: 'NasdaqGS', sector: 'Technology',
        industry: 'Semiconductors', changePercent: 0.16, marketCap: 3.39e12, trailingPE: 15.19, forwardPE: 8.51,
        eps: 9.31, dividendYield: 0.73, beta: 2.32, low52: 118.25, high52: 243.37, profitMargin: 62.5,
        revenueGrowth: 103.2, debtToEquity: 12.4, targetMean: 231.21, targetLow: 135, targetHigh: 350, analysts: 58,
        rating: 'buy', trend: [11, 40, 12, 2, 0], employees: 36000, website: 'https://www.nvidia.com',
        summary: 'NVIDIA Corporation provides graphics and compute and networking solutions in the United States, '
            'Taiwan, China, and internationally. The Compute & Networking segment includes data center accelerated '
            'computing platforms and AI solutions and software.',
      );

  @override
  Future<List<ChartPoint>> chart(String symbol, ChartRange range) async => [
        for (var i = 0; i < 250; i++)
          (
            time: DateTime(2025, 12, 22).add(Duration(days: i * 365 ~/ 250)),
            close: 180 + 50 * math.sin(i / 25) - i * 0.15,
          ),
      ];
}

class _MemoryStore extends PortfolioStore {
  @override
  Future<void> save(List<Position> positions, Set<String> importedKeys, Advice? advice) async {}
}

PortfolioController _controller() {
  final c = PortfolioController(store: _MemoryStore(), research: _FakeResearch())
    ..loaded = true
    ..positions = [
      Position(
          id: 'o', ticker: 'ORCL', name: 'Oracle Corporation', quantity: 0.79110121, buyPrice: 100.02,
          buyDate: DateTime(2026, 12, 14), currentPrice: 120.01, previousClose: 112.42),
      Position(
          id: 's', ticker: 'ORCL', name: 'Oracle Corporation', quantity: 0.1977753, buyPrice: 100.02,
          buyDate: DateTime(2026, 12, 14), sellPrice: 120.29, sellDate: DateTime(2026, 12, 17)),
      for (final (i, q, px, d) in [(1, 2.0, 1510.5, 3), (2, 1.0, 1622.0, 8), (3, 0.5, 1700.0, 15)])
        Position(
            id: 'r$i', ticker: 'RHM.DE', name: 'Rheinmetall AG', quantity: q, buyPrice: px, currency: 'EUR',
            buyDate: DateTime(2026, 12, d), currentPrice: 1688.5, previousClose: 1701.0),
    ]
    ..picksAt = DateTime(2026, 12, 18, 11, 0)
    ..picks = [
      for (final (t, name, px, tg, n, b, r) in [
        ('NOW', 'ServiceNow', 79.14, 148.69, 46, 1.02, 'strong_buy'),
        ('AMAT', 'Applied Materials', 326.57, 543.11, 35, 1.71, 'strong_buy'),
        ('MSFT', 'Microsoft', 439.2, 634.7, 54, 1.06, 'strong_buy'),
        ('SAP.DE', 'SAP', 185.0, 243.95, 27, 0.73, 'buy'),
      ])
        MarketPick(
            ticker: t, name: name, currency: t.endsWith('.DE') ? 'EUR' : 'USD', price: px, target: tg,
            analysts: n, rating: r, beta: b),
    ];
  return c;
}

Future<void> _pumpApp(WidgetTester tester, PortfolioController c) async {
  tester.view.physicalSize = const Size(1180, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(BWatchApp(controller: c, shell: DesktopShell(c)));
  await tester.pump();
}

/// Loads the real macOS system font and Material icons so golden images look
/// like the app (tests otherwise draw every character as a block).
Future<void> _loadRealFonts() async {
  Future<void> load(String family, String path) async {
    final f = File(path);
    if (!f.existsSync()) return;
    final bytes = await f.readAsBytes();
    await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }

  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay', '.AppleSystemUIFont']) {
    await load(family, '/System/Library/Fonts/SFNS.ttf');
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/Projects/flutter/sdk';
  await load('MaterialIcons', '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
}

void main() {
  setUpAll(_loadRealFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('summary cards all have the same height', (tester) async {
    await _pumpApp(tester, _controller());
    final heights = [
      for (final label in ['Current value', 'Total gain', 'Today', 'Realized (sold)'])
        tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(Card)).first).height,
    ];
    expect(heights.toSet().length, 1, reason: 'card heights: $heights');
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/portfolio.png'));

    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text("Stocks I'm following"), findsOneWidget);
    expect(find.text('Suggested by analysts'), findsOneWidget);
    expect(find.text('+87.88%'), findsOneWidget); // ServiceNow 79.14 -> 148.69
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/portfolio_picks.png'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('following list: star a pick, set a buy alert, the line shows the buy zone', (tester) async {
    final c = _controller()
      ..following = [
        FollowedStock(ticker: 'AMZN', name: 'Amazon.com', currentPrice: 201.3, previousClose: 205.0, buyBelow: 210),
        FollowedStock(ticker: 'NVDA', name: 'NVIDIA', currentPrice: 140.5, previousClose: 138.2),
      ];
    c.history['AMZN'] = [for (var i = 0; i < 22; i++) 225 - i * 1.1 + 4 * math.sin(i / 2)];
    c.history['NVDA'] = [for (var i = 0; i < 22; i++) 131 + i * 0.45 + 3 * math.sin(i / 3)];
    await _pumpApp(tester, c);
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Buy zone'), findsOneWidget);
    expect(find.text('No buy alert · click to set one'), findsOneWidget);

    await tester.tap(find.byTooltip("Follow: add to Stocks I'm following").first);
    await tester.pumpAndSettle();
    expect(c.isFollowed('NOW'), isTrue);

    await tester.tap(find.text('NVIDIA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('−10%'));
    await tester.pump();
    // Following a stock refreshes prices, which stamps the real time in the header.
    c.lastRefresh = DateTime(2026, 12, 22, 10, 30);
    c.notifyListeners();
    await tester.pump();
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/follow_alert_dialog.png'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(c.following.firstWhere((f) => f.ticker == 'NVDA').buyBelow, 126.45);
    expect(find.textContaining('Alert under 126.45 USD'), findsOneWidget);
    // Following a stock refreshes prices, which stamps the real time in the header.
    c.lastRefresh = DateTime(2026, 12, 22, 10, 30);
    c.notifyListeners();
    await tester.pump();
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/portfolio_following.png'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('research: search a stock, open it, see figures and the AI analysis', (tester) async {
    tester.view.physicalSize = const Size(1180, 1500);
    tester.view.devicePixelRatio = 1;
    final c = _controller()
      ..analyses['NVDA'] = StockAnalysis(
        symbol: 'NVDA', verdict: 'BUY', currency: 'USD', createdAt: DateTime(2026, 12, 22, 10, 30),
        headline: 'Cheap for its growth, but expect big swings.',
        summary: 'NVIDIA trades at about 8.5 times next year\'s earnings while revenue doubled. Demand for data '
            'center chips remains strong, though export limits and customer concentration are real risks.',
        strengths: ['Dominant AI accelerator share', 'Very high margins', 'Low forward P/E'],
        risks: ['Export restrictions to China', 'High beta: falls hard in sell-offs', 'Few large customers'],
        news: [(date: '2026-12-18', title: 'New data center chip ships early', impact: 'positive')],
        fairValue: 205, buyBelow: 130, risk: 'high', confidence: 70, horizon: '12 months',
      );
    c.settings.anthropicApiKey = 'k';
    await tester.pumpWidget(BWatchApp(controller: c, shell: DesktopShell(c)));
    await tester.pump();
    addTearDown(tester.view.reset);

    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Research')));
    // The sidebar is a window drag area that also listens for double clicks, so a click lands after that timeout.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Look up any stock'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nvid');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('NVD.DE'), findsOneWidget);
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/research_search.png'));

    await tester.tap(find.text('NVDA'));
    await tester.pumpAndSettle();
    expect(c.researchSymbol, 'NVDA');
    expect(c.recentResearch, ['NVDA']);
    expect(find.text('What analysts say'), findsOneWidget);
    expect(find.text('Buy'), findsWidgets);
    expect(find.text('Alert me under 130.00 USD'), findsOneWidget);
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/research_stock.png'));

    await tester.tap(find.text('Alert me under 130.00 USD'));
    await tester.pumpAndSettle();
    expect(c.following.single.buyBelow, 130);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('sidebar fits the Transactions label and the Import button is renamed', (tester) async {
    await _pumpApp(tester, _controller());
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Import Revolut'), findsNothing);
    final label = tester.getRect(find.text('Transactions'));
    final rail = tester.getRect(find.byType(NavigationRail));
    expect(label.left, greaterThanOrEqualTo(rail.left));
    expect(label.right, lessThanOrEqualTo(rail.right));
    // Centred in the rail, within a pixel.
    expect((label.center.dx - rail.center.dx).abs(), lessThan(1.5));
    // One line, not wrapped.
    expect(label.height, lessThan(20));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the stock filter hides ORCL on Portfolio and Transactions', (tester) async {
    final c = _controller();
    await _pumpApp(tester, c);
    // Tests draw shadows as solid outlines unless told otherwise.
    debugDisableShadows = false;
    expect(find.text('All stocks'), findsOneWidget);

    await tester.tap(find.text('All stocks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'ORCL'));
    await tester.pumpAndSettle();
    expect(c.settings.hiddenTickers, {'ORCL'});
    await tester.pump();
    try {
      await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/portfolio_filter.png'));
    } finally {
      debugDisableShadows = true;
    }

    // Menu closed: only the RHM.DE card is left and the totals follow it.
    await tester.tapAt(const Offset(400, 50)); // empty header area
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 stocks'), findsOneWidget);
    expect(find.text('ORCL'), findsNothing);
    expect(find.text('RHM.DE'), findsOneWidget);
    expect(c.visibleTotals.invested, closeTo(5493, 1e-9));

    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ORCL'), findsNothing);
    expect(find.text('1 of 2 stocks'), findsOneWidget);

    // Hiding everything leaves a way back.
    await tester.tap(find.text('1 of 2 stocks'));
    await tester.pumpAndSettle();
    // The open menu sits in the app overlay, which the default finder treats as
    // off screen on this page; it is drawn and tappable (checked in a render).
    await tester.tap(find.text('Hide all', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 50)); // empty header area
    await tester.pumpAndSettle();
    expect(find.text('The filter hides all transactions.'), findsOneWidget);
    await tester.tap(find.text('Show all stocks'));
    await tester.pumpAndSettle();
    expect(find.text('All stocks'), findsOneWidget);
    expect(c.settings.hiddenTickers, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the sell alert can be changed from the stock details', (tester) async {
    final c = _controller();
    await _pumpApp(tester, c);
    await tester.tap(find.text('RHM.DE'));
    await tester.pumpAndSettle();
    expect(find.text('Sell alert'), findsOneWidget);
    expect(find.text('Default from Settings'), findsOneWidget);

    final field = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(field, '5');
    await tester.pump();
    // Average 1,569.43 + 5% = 1,647.90: already reached at 1,688.50.
    expect(find.textContaining('reaches 1,647.90 EUR'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(c.holdingOf('RHM.DE')!.alertPercent, 5);
    expect(c.positions.where((p) => p.ticker == 'RHM.DE').every((p) => p.alertPercent == 5), isTrue);
    expect(c.holdingOf('ORCL')!.alertPercent, 10);
    expect(find.text('Set for this stock'), findsOneWidget);
    await expectLater(find.byType(BWatchApp), matchesGoldenFile('goldens/stock_alert.png'));

    await tester.tap(find.text('Use default (10%)'));
    await tester.pumpAndSettle();
    expect(c.holdingOf('RHM.DE')!.alertPercent, 10);
    expect(c.holdingOf('RHM.DE')!.hasOwnAlert, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
