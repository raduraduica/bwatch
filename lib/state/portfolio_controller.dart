import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/followed_stock.dart';
import '../models/position.dart';
import '../services/ai_advisor.dart';
import '../services/holdings.dart';
import '../services/market_picks.dart';
import '../services/price_service.dart';
import '../services/revolut_import.dart';
import '../services/stock_research.dart';
import '../services/storage.dart';
import '../services/transactions.dart';

class PortfolioTotals {
  PortfolioTotals({
    required this.invested,
    required this.value,
    required this.dayChange,
    required this.realized,
    required this.complete,
  });

  /// Cost of the open lots, in the base currency.
  final double invested;

  /// Market value of the open lots, in the base currency.
  final double value;
  final double dayChange;

  /// Profit from closed lots, in the base currency.
  final double realized;

  /// False while some open lot has no price yet.
  final bool complete;

  double get gain => value - invested;
  double get gainPercent => invested == 0 ? 0 : gain / invested * 100;
  double get dayChangePercent => value - dayChange == 0 ? 0 : dayChange / (value - dayChange) * 100;
}

class PortfolioController extends ChangeNotifier {
  PortfolioController({
    PriceService? prices,
    PortfolioStore? store,
    MarketPicksService? picksService,
    StockResearchService? research,
  })  : _prices = prices ?? PriceService(),
        _store = store ?? PortfolioStore(),
        _picksService = picksService ?? MarketPicksService() {
    this.research = research ?? StockResearchService(yahoo: _picksService);
  }

  /// Stock search, details and history for the Research page.
  late final StockResearchService research;

  /// The stock open on the Research page.
  String? researchSymbol;

  /// Stocks opened on the Research page, newest first.
  List<String> recentResearch = [];

  /// The last AI analysis of each stock, kept between launches.
  final Map<String, StockAnalysis> analyses = {};
  final Set<String> analyzing = {};
  final Map<String, String> analysisErrors = {};

  /// Called when something asks to show the Research page.
  VoidCallback? onShowResearch;

  /// Opens [symbol] on the Research page.
  void openResearch(String symbol) {
    final t = symbol.trim().toUpperCase();
    if (t.isEmpty) return;
    researchSymbol = t;
    recentResearch = [t, ...recentResearch.where((e) => e != t)].take(10).toList();
    unawaited(_saveResearch());
    notifyListeners();
    onShowResearch?.call();
  }

  void forgetRecent(String symbol) {
    recentResearch = recentResearch.where((e) => e != symbol).toList();
    unawaited(_saveResearch());
    notifyListeners();
  }

  /// Asks Claude to analyze [profile]; the result lands in [analyses].
  Future<void> analyzeStock(StockProfile profile) async {
    final t = profile.symbol;
    if (analyzing.contains(t)) return;
    analyzing.add(t);
    analysisErrors.remove(t);
    notifyListeners();
    try {
      analyses[t] = await AiAdvisor(settings.anthropicApiKey).analyzeStock(
        profile: profile,
        holding: holdingOf(t),
        riskProfile: settings.riskProfile,
      );
      await _saveResearch();
    } catch (e) {
      analysisErrors[t] = e.toString().replaceFirst('Exception: ', '');
    } finally {
      analyzing.remove(t);
      notifyListeners();
    }
  }

  Future<void> _loadResearch() async {
    final p = await SharedPreferences.getInstance();
    recentResearch = p.getStringList('recentResearch') ?? [];
    try {
      final raw = p.getString('analyses');
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          analyses[k as String] = StockAnalysis.fromJson(Map<String, dynamic>.from(v as Map));
        });
      }
    } catch (_) {
      // Old or damaged analyses are simply dropped.
    }
  }

  Future<void> _saveResearch() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('recentResearch', recentResearch);
    await p.setString('analyses', jsonEncode(analyses.map((k, v) => MapEntry(k, v.toJson()))));
  }

  final PriceService _prices;
  final MarketPicksService _picksService;

  /// Stocks analysts rate as buys, best expected return first (null: not loaded).
  List<MarketPick>? picks;
  String? picksError;
  bool picksLoading = false;
  DateTime? picksAt;

  /// Reloads the analyst picks when [force] or when they are over 6 hours old.
  Future<void> loadPicks({bool force = false}) async {
    if (picksLoading) return;
    if (!force && picksAt != null && DateTime.now().difference(picksAt!) < const Duration(hours: 6)) return;
    picksLoading = true;
    notifyListeners();
    try {
      final watch = settings.watchlist.split(RegExp(r'[\s,;]+')).map((t) => t.trim().toUpperCase()).where((t) => t.isNotEmpty);
      picks = await _picksService.load([...marketUniverse, ...watch]);
      picksError = null;
      picksAt = DateTime.now();
    } catch (e) {
      picksError = e.toString().replaceFirst('Exception: ', '');
    } finally {
      picksLoading = false;
      notifyListeners();
    }
  }
  final PortfolioStore _store;

  Settings settings = Settings();
  List<Position> positions = [];
  Set<String> _importedKeys = {};
  Advice? advice;

  final Map<String, List<double>> history = {};
  final Map<String, double> _fxToBase = {};

  bool loaded = false;
  bool refreshing = false;
  DateTime? lastRefresh;
  final Map<String, String> priceErrors = {};

  bool adviceLoading = false;
  String? adviceError;

  /// Called once each time a holding crosses its sell threshold.
  void Function(Holding h)? onSellAlert;

  /// Stocks you follow without owning them, in the order you added them.
  List<FollowedStock> following = [];

  /// Called once each time a followed stock drops to its buy price.
  void Function(FollowedStock f)? onBuyAlert;

  bool isFollowed(String ticker) => following.any((f) => f.ticker == ticker);

  Future<void> follow(String ticker, {String name = '', String currency = 'USD'}) async {
    final t = ticker.trim().toUpperCase();
    if (t.isEmpty || isFollowed(t)) return;
    following.add(FollowedStock(ticker: t, name: name, currency: currency));
    await FollowedStock.saveAll(following);
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> unfollow(String ticker) async {
    following.removeWhere((f) => f.ticker == ticker);
    await FollowedStock.saveAll(following);
    notifyListeners();
  }

  /// Sets the price under which you want to buy [ticker]; null removes the alert.
  Future<void> setBuyAlert(String ticker, double? below) async {
    final f = following.where((f) => f.ticker == ticker).firstOrNull;
    if (f == null) return;
    f
      ..buyBelow = below
      ..alerted = false;
    _checkBuyAlert(f);
    await FollowedStock.saveAll(following);
    notifyListeners();
  }

  void _checkBuyAlert(FollowedStock f) {
    final below = f.buyBelow, price = f.currentPrice;
    if (below == null || price == null) return;
    if (!f.alerted && price <= below) {
      f.alerted = true;
      onBuyAlert?.call(f);
    } else if (f.alerted && price > below * 1.01) {
      // Re-arm once the price is clearly back above, so it does not notify on every refresh.
      f.alerted = false;
    }
  }

  Timer? _timer;

  /// One entry per stock you own, all its open purchases added up.
  List<Holding> get holdings => buildHoldings(positions, defaultAlert: settings.alertPercent);

  Holding? holdingOf(String ticker) => holdings.where((h) => h.ticker == ticker).firstOrNull;

  /// Every purchase and sale, newest first.
  List<Trade> get trades => buildTrades(positions);

  /// Lots split from the same purchase as [p], [p] included.
  List<Position> purchaseLots(Position p) {
    final key = purchaseKey(p);
    return positions.where((e) => purchaseKey(e) == key).toList();
  }

  double toBase(double amount, String currency) => amount * (_fxToBase[currency] ?? 1);

  bool hasFx(String currency) => currency == settings.baseCurrency || _fxToBase.containsKey(currency);

  PortfolioTotals get totals => _totalsOf(positions);

  /// Totals of the stocks the filter shows.
  PortfolioTotals get visibleTotals => _totalsOf(positions.where((p) => isVisible(p.ticker)));

  /// Every stock ever recorded, open or sold, alphabetically.
  List<String> get allTickers => positions.map((p) => p.ticker).toSet().toList()..sort();

  bool isVisible(String ticker) => !settings.hiddenTickers.contains(ticker);

  /// True when the filter hides at least one recorded stock.
  bool get isFiltered => allTickers.any((t) => !isVisible(t));

  List<Holding> get visibleHoldings => holdings.where((h) => isVisible(h.ticker)).toList();
  List<Trade> get visibleTrades => trades.where((t) => isVisible(t.ticker)).toList();

  /// Replaces the set of hidden stocks and remembers it between launches.
  Future<void> setHiddenTickers(Set<String> hidden) async {
    settings.hiddenTickers = hidden;
    notifyListeners();
    await settings.save();
  }

  PortfolioTotals _totalsOf(Iterable<Position> lots) {
    var invested = 0.0, value = 0.0, day = 0.0, realized = 0.0;
    var complete = true;
    for (final p in lots) {
      if (p.isOpen) {
        if (p.currentPrice == null) {
          complete = false;
          continue;
        }
        invested += toBase(p.cost, p.currency);
        value += toBase(p.value!, p.currency);
        if (p.previousClose != null) {
          day += toBase((p.currentPrice! - p.previousClose!) * p.quantity, p.currency);
        }
      } else {
        realized += toBase(p.gain ?? 0, p.currency);
      }
    }
    return PortfolioTotals(invested: invested, value: value, dayChange: day, realized: realized, complete: complete);
  }

  Future<void> init() async {
    settings = await Settings.load();
    final data = await _store.load();
    positions = data.positions;
    _importedKeys = data.importedKeys;
    advice = data.advice;
    following = await FollowedStock.loadAll();
    await _loadResearch();
    loaded = true;
    notifyListeners();
    _restartTimer();
    unawaited(refresh());
    unawaited(loadPicks());
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(minutes: settings.refreshMinutes.clamp(1, 120)), (_) {
      refresh();
      loadPicks();
    });
  }

  Future<void> refresh() async {
    if (refreshing) return;
    refreshing = true;
    notifyListeners();
    try {
      final tickers = {
        ...positions.where((p) => p.isOpen).map((p) => p.ticker),
        ...following.map((f) => f.ticker),
      };
      final quotes = <String, Quote>{};
      await Future.wait(tickers.map((t) async {
        try {
          quotes[t] = await _prices.quote(t);
          priceErrors.remove(t);
        } catch (e) {
          priceErrors[t] = e.toString().replaceFirst('Exception: ', '');
        }
      }));

      final now = DateTime.now();
      for (final p in positions.where((p) => p.isOpen)) {
        final q = quotes[p.ticker];
        if (q == null) continue;
        p
          ..currentPrice = q.price
          ..previousClose = q.previousClose
          ..lastUpdated = now;
        if (p.name.isEmpty && q.name.isNotEmpty) p.name = q.name;
        if (q.history.isNotEmpty) history[p.ticker] = q.history;
      }
      holdings.forEach(_checkAlert);

      for (final f in following) {
        final q = quotes[f.ticker];
        if (q == null) continue;
        f
          ..currentPrice = q.price
          ..previousClose = q.previousClose
          ..currency = q.currency;
        if (f.name.isEmpty && q.name.isNotEmpty) f.name = q.name;
        if (q.history.isNotEmpty) history[f.ticker] = q.history;
        _checkBuyAlert(f);
      }
      if (following.isNotEmpty) await FollowedStock.saveAll(following);

      final currencies = positions.map((p) => p.currency).toSet()..remove(settings.baseCurrency);
      await Future.wait(currencies.map((c) async {
        try {
          _fxToBase[c] = await _prices.fxRate(c, settings.baseCurrency);
        } catch (_) {
          // Keep the last known rate.
        }
      }));

      lastRefresh = now;
      await _save();
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  /// Alerts on the whole holding: today's price against the average buy price.
  void _checkAlert(Holding p) {
    final g = p.gainPercent;
    if (g == null) return;
    final threshold = p.alertPercent;
    if (!p.alerted && g >= threshold) {
      p.alerted = true;
      onSellAlert?.call(p);
    } else if (p.alerted && g < threshold - 1) {
      // Re-arm once the price has dropped clearly below the threshold, so a
      // price hovering at the line does not notify on every refresh.
      p.alerted = false;
    }
  }

  Future<void> _save() => _store.save(positions, _importedKeys, advice);

  Future<void> upsert(Position p) async {
    final i = positions.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      // Lots split from the same purchase keep the same purchase details.
      final old = positions[i];
      final key = purchaseKey(old);
      for (final sib in positions.where((e) => e.id != old.id && purchaseKey(e) == key)) {
        sib
          ..ticker = p.ticker
          ..name = p.name
          ..buyPrice = p.buyPrice
          ..buyDate = p.buyDate
          ..currency = p.currency;
      }
      positions[i] = p;
    } else {
      positions.add(p);
    }
    p.alerted = false;
    await _save();
    notifyListeners();
    unawaited(refresh());
  }

  /// Saves a lot from the purchase dialog, then records the partial sales
  /// found in its screenshot, oldest first.
  Future<void> save(Position p, List<({double price, DateTime date, double quantity})> sales) async {
    await upsert(p);
    for (final s in sales) {
      if (!p.isOpen || s.quantity <= 0) break;
      await sell(p, price: s.price, date: s.date, quantity: s.quantity);
    }
  }

  /// Puts sold shares back: into the open part of the same purchase if there
  /// is one, otherwise the lot simply becomes open again.
  Future<void> undoSale(List<Position> soldLots) async {
    for (final lot in soldLots.where((l) => !l.isOpen)) {
      final open = purchaseLots(lot).where((l) => l.isOpen && l.id != lot.id).firstOrNull;
      if (open != null) {
        open.quantity += lot.quantity;
        positions.removeWhere((e) => e.id == lot.id);
      } else {
        lot
          ..sellPrice = null
          ..sellDate = null
          ..alerted = false;
      }
    }
    await _save();
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> remove(Position p) async {
    positions.removeWhere((e) => e.id == p.id);
    await _save();
    notifyListeners();
  }

  Future<void> sell(
    Position p, {
    required double price,
    required DateTime date,
    double? quantity,
  }) async {
    final q = quantity ?? p.quantity;
    if (q < p.quantity - 1e-9) {
      positions.add(Position(
        id: const Uuid().v4(),
        ticker: p.ticker,
        name: p.name,
        quantity: q,
        buyPrice: p.buyPrice,
        buyDate: p.buyDate,
        currency: p.currency,
        sellPrice: price,
        sellDate: date,
        source: p.source,
      ));
      p.quantity -= q;
    } else {
      p
        ..sellPrice = price
        ..sellDate = date;
    }
    await _save();
    notifyListeners();
  }

  /// Sets one sell-alert percentage for every open purchase of [ticker].
  /// Sets the sell alert of every open purchase of [ticker]; null goes back
  /// to the default from Settings.
  Future<void> setHoldingAlert(String ticker, double? percent) async {
    for (final p in positions.where((p) => p.isOpen && p.ticker == ticker)) {
      p
        ..alertPercent = percent
        ..alerted = false;
    }
    await _save();
    notifyListeners();
    unawaited(refresh());
  }

  /// Sells shares of a holding, oldest purchases first.
  Future<ImportResult> sellHolding(String ticker, {required double quantity, required double price, required DateTime date}) {
    final h = holdingOf(ticker);
    return addTrades([
      TradeRow(
        date: date,
        ticker: ticker,
        isBuy: false,
        quantity: quantity,
        price: price,
        currency: h?.currency ?? 'USD',
        key: 'manual-sell|${const Uuid().v4()}',
      ),
    ]);
  }

  /// True when a trade like [row] is already recorded, however it was entered.
  bool isRecorded(TradeRow row) => isAlreadyRecorded(row, trades);

  /// Adds trades the user reviewed (e.g. from a dropped screenshot). Buys become
  /// lots; sells close the oldest open lots of that stock.
  Future<ImportResult> addTrades(List<TradeRow> rows, {Map<String, String> names = const {}}) async {
    final before = positions.map((p) => p.id).toSet();
    final result = RevolutImporter.apply(rows..sort((a, b) => a.date.compareTo(b.date)), positions, _importedKeys,
        skipRecorded: false);
    for (final p in positions.where((p) => !before.contains(p.id) && p.name.isEmpty)) {
      p.name = names[p.ticker] ?? '';
    }
    await _save();
    notifyListeners();
    unawaited(refresh());
    return result;
  }

  Future<ImportResult> importRevolut(String csv) async {
    final trades = RevolutImporter.parse(csv);
    final result = RevolutImporter.apply(trades, positions, _importedKeys);
    await _save();
    notifyListeners();
    unawaited(refresh());
    return result;
  }

  Future<void> saveSettings(Settings s) async {
    final currencyChanged = s.baseCurrency != settings.baseCurrency;
    final intervalChanged = s.refreshMinutes != settings.refreshMinutes;
    settings = s;
    await s.save();
    if (currencyChanged) _fxToBase.clear();
    if (intervalChanged) _restartTimer();
    // Thresholds may have changed: re-evaluate alerts on the next refresh.
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> runAdvisor() async {
    if (adviceLoading) return;
    adviceLoading = true;
    adviceError = null;
    notifyListeners();
    try {
      advice = await AiAdvisor(settings.anthropicApiKey).advise(
        open: holdings,
        baseCurrency: settings.baseCurrency,
        budget: settings.budget,
        riskProfile: settings.riskProfile,
        watchlist: settings.watchlist,
      );
      await _save();
    } catch (e) {
      adviceError = e.toString();
    } finally {
      adviceLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
