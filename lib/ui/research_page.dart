import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/stock_research.dart';
import '../state/portfolio_controller.dart';
import 'portfolio_page.dart';
import 'position_dialogs.dart';
import 'stock_logo.dart';
import 'theme.dart';

/// Search any stock, see its figures, chart and analyst view, and ask Claude
/// for an analysis.
class ResearchPage extends StatefulWidget {
  const ResearchPage({super.key, required this.c, required this.openSettings});
  final PortfolioController c;
  final VoidCallback openSettings;

  @override
  State<ResearchPage> createState() => _ResearchPageState();
}

class _ResearchPageState extends State<ResearchPage> {
  PortfolioController get c => widget.c;

  final _query = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  int _searchSeq = 0;
  List<SearchHit>? _hits;
  bool _searching = false;
  String? _searchError;

  String? _symbol;
  StockProfile? _profile;
  bool _profileLoading = false;
  String? _profileError;

  ChartRange _range = ChartRange.year;
  List<ChartPoint>? _chart;
  bool _chartLoading = false;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    _onController();
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onController() {
    final s = c.researchSymbol;
    if (s != null && s != _symbol) _load(s);
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _hits = null;
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_searchSeq;
    try {
      final hits = await c.research.search(q);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _hits = hits;
        _searchError = null;
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searchError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  void _open(String symbol) {
    _debounce?.cancel();
    _searchSeq++;
    _query.clear();
    _focus.unfocus();
    setState(() {
      _hits = null;
      _searching = false;
    });
    c.openResearch(symbol);
  }

  Future<void> _load(String symbol) async {
    setState(() {
      _symbol = symbol;
      _profile = null;
      _profileError = null;
      _profileLoading = true;
      _chart = null;
    });
    unawaited(_loadChart());
    try {
      final p = await c.research.profile(symbol);
      if (!mounted || _symbol != symbol) return;
      setState(() => _profile = p);
    } catch (e) {
      if (!mounted || _symbol != symbol) return;
      setState(() => _profileError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted && _symbol == symbol) setState(() => _profileLoading = false);
    }
  }

  Future<void> _loadChart() async {
    final symbol = _symbol, range = _range;
    if (symbol == null) return;
    setState(() => _chartLoading = true);
    try {
      final pts = await c.research.chart(symbol, range);
      if (!mounted || _symbol != symbol || _range != range) return;
      setState(() => _chart = pts);
    } catch (_) {
      if (!mounted || _symbol != symbol || _range != range) return;
      setState(() => _chart = const []);
    } finally {
      if (mounted && _symbol == symbol && _range == range) setState(() => _chartLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final searching = _query.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Research',
          subtitle: 'Search any stock or ETF to see its figures and get an AI analysis',
          actions: [
            if (_symbol != null && !searching)
              IconButton(
                tooltip: 'Reload',
                onPressed: _profileLoading ? null : () => _load(_symbol!),
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _onQueryChanged(_query.text = '')},
            child: TextField(
              controller: _query,
              focusNode: _focus,
              onChanged: _onQueryChanged,
              onSubmitted: (q) {
                if (q.trim().isEmpty) return;
                final hits = _hits;
                _open(hits != null && hits.isNotEmpty ? hits.first.symbol : q);
              },
              decoration: InputDecoration(
                hintText: 'Search by company name or ticker, e.g. Nvidia, SAP, ASML.AS',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searching
                    ? IconButton(
                        tooltip: 'Clear',
                        onPressed: () => _onQueryChanged(_query.text = ''),
                        icon: const Icon(Icons.close),
                      )
                    : null,
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        if (!searching && c.recentResearch.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Recent', style: muted),
                for (final t in c.recentResearch)
                  InputChip(
                    label: Text(t),
                    selected: t == _symbol,
                    showCheckmark: false,
                    onPressed: () => _open(t),
                    onDeleted: () => c.forgetRecent(t),
                    deleteButtonTooltipMessage: 'Remove from recent',
                  ),
              ],
            ),
          ),
        Expanded(
          child: searching
              ? _results(context)
              : _symbol == null
              ? _Welcome(onPick: _open)
              : _analysis(context),
        ),
      ],
    );
  }

  Widget _results(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final hits = _hits;
    Widget body;
    if (_searchError != null) {
      body = Padding(
        padding: const EdgeInsets.all(20),
        child: Text(_searchError!, style: muted),
      );
    } else if (hits == null) {
      body = const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    } else if (hits.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          _searching
              ? 'Searching…'
              : 'Nothing found. Press Enter to open "${_query.text.trim().toUpperCase()}" as a ticker.',
          style: muted,
        ),
      );
    } else {
      final owned = {for (final h in c.holdings) h.ticker};
      body = Column(
        children: [
          for (var i = 0; i < hits.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 68),
            InkWell(
              onTap: () => _open(hits[i].symbol),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    StockLogo(hits[i].symbol, size: 36),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  hits[i].name,
                                  overflow: TextOverflow.ellipsis,
                                  style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(hits[i].symbol, style: muted),
                              if (owned.contains(hits[i].symbol)) ...[
                                const SizedBox(width: 8),
                                Text(
                                  'You own it',
                                  style: muted.copyWith(fontWeight: FontWeight.w600, color: th.colorScheme.primary),
                                ),
                              ],
                              if (c.isFollowed(hits[i].symbol)) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.star, size: 14, color: Colors.amber.shade700),
                              ],
                            ],
                          ),
                          Text(
                            [hits[i].type, hits[i].exchange, hits[i].sector].where((e) => e.isNotEmpty).join(' · '),
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: th.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      children: [
        Card(clipBehavior: Clip.antiAlias, child: body),
        const SizedBox(height: 6),
        Text(
          'The same company often trades on several exchanges; pick the listing you buy on (e.g. RHM.DE for XETRA).',
          style: muted,
        ),
      ],
    );
  }

  Widget _analysis(BuildContext context) {
    final th = Theme.of(context);
    final p = _profile;
    if (p == null) {
      return Center(
        child: _profileLoading
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_off, size: 40, color: th.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 10),
                  Text(_profileError ?? 'No data', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: () => _load(_symbol!), child: const Text('Try again')),
                ],
              ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 980;
        final figures = _FiguresCard(p: p);
        final analysts = _AnalystsCard(p: p);
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            _HeaderCard(p: p, c: c),
            const SizedBox(height: 12),
            _ChartCard(
              points: _chart,
              loading: _chartLoading,
              range: _range,
              currency: p.currency,
              onRange: (r) {
                setState(() => _range = r);
                _loadChart();
              },
            ),
            const SizedBox(height: 12),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: figures),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: analysts),
                ],
              )
            else ...[
              figures,
              const SizedBox(height: 12),
              analysts,
            ],
            const SizedBox(height: 12),
            _AiCard(p: p, c: c, openSettings: widget.openSettings),
            if (p.summary.isNotEmpty || p.sector.isNotEmpty) ...[const SizedBox(height: 12), _AboutCard(p: p)],
            const SizedBox(height: 8),
            Text(
              'Data from Yahoo Finance, may be delayed. This is not financial advice.',
              style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick});
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.travel_explore, size: 48, color: th.colorScheme.primary),
            const SizedBox(height: 12),
            Text('Look up any stock', style: th.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Type a company name or a ticker above. You get its price history, valuation, what analysts think, '
              'and an AI analysis with the latest news.',
              textAlign: TextAlign.center,
              style: TextStyle(color: th.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final t in ['NVDA', 'MSFT', 'ASML.AS', 'SAP.DE', 'VUSA.L'])
                  ActionChip(label: Text(t), onPressed: () => onPick(t)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _num(num? v, {int digits = 2, String suffix = ''}) =>
    v == null ? '—' : '${NumberFormat.decimalPatternDigits(decimalDigits: digits).format(v)}$suffix';

String _compact(num? v, [String currency = '']) =>
    v == null ? '—' : '${NumberFormat.compact().format(v)}${currency.isEmpty ? '' : ' $currency'}';

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.p, required this.c});
  final StockProfile p;
  final PortfolioController c;

  Future<void> _buy(BuildContext context) async {
    final r = await showPositionDialog(
      context,
      defaultAlert: c.settings.alertPercent,
      apiKey: c.settings.anthropicApiKey,
      ticker: p.symbol,
      name: p.name,
      currency: p.currency,
    );
    if (r != null) await c.save(r.position, r.sales);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final h = c.holdingOf(p.symbol);
    final followed = c.isFollowed(p.symbol);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            StockLogo(p.symbol, size: 52),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    overflow: TextOverflow.ellipsis,
                    style: th.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text([p.symbol, p.exchange, p.sector].where((e) => e.isNotEmpty).join(' · '), style: muted),
                  if (h != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'You own ${qty(h.quantity)} shares at ${money(h.averagePrice, h.currency)}'
                      '${h.gainPercent == null ? '' : ' · ${h.gainPercent! >= 0 ? '+' : ''}${h.gainPercent!.toStringAsFixed(2)}%'}',
                      style: th.textTheme.bodySmall!.copyWith(
                        color: th.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  money(p.price, p.currency),
                  style: th.textTheme.headlineSmall!.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Today', style: muted),
                    const SizedBox(width: 6),
                    ChangePill(p.changePercent),
                  ],
                ),
              ],
            ),
            const SizedBox(width: 20),
            IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        followed ? c.unfollow(p.symbol) : c.follow(p.symbol, name: p.name, currency: p.currency),
                    icon: Icon(
                      followed ? Icons.star : Icons.star_border,
                      size: 18,
                      color: followed ? Colors.amber.shade700 : null,
                    ),
                    label: Text(followed ? 'Following' : 'Follow'),
                  ),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    onPressed: () => _buy(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Record purchase'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.points,
    required this.loading,
    required this.range,
    required this.currency,
    required this.onRange,
  });
  final List<ChartPoint>? points;
  final bool loading;
  final ChartRange range;
  final String currency;
  final ValueChanged<ChartRange> onRange;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final pts = points ?? const <ChartPoint>[];
    final change = pts.length < 2 ? null : (pts.last.close / pts.first.close - 1) * 100;
    final color = (change ?? 0) >= 0 ? gainColor : lossColor;
    final dateFmt = range == ChartRange.fiveYears ? DateFormat('MMM yyyy') : DateFormat('d MMM yyyy');

    Widget chart;
    if (pts.length < 2) {
      chart = Center(
        child: loading
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : Text('No price history', style: muted),
      );
    } else {
      final lo = pts.map((e) => e.close).reduce((a, b) => a < b ? a : b);
      final hi = pts.map((e) => e.close).reduce((a, b) => a > b ? a : b);
      final pad = (hi - lo) * 0.08 + 1e-9;
      chart = LineChart(
        LineChartData(
          minY: lo - pad,
          maxY: hi + pad,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: (hi - lo + 2 * pad) / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: th.colorScheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: (pts.length / 4).ceilToDouble(),
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 || i >= pts.length || v == meta.max) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      (range == ChartRange.fiveYears ? DateFormat('yyyy') : DateFormat('d MMM')).format(pts[i].time),
                      style: muted,
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 56,
                interval: (hi - lo + 2 * pad) / 4,
                getTitlesWidget: (v, meta) => v == meta.max || v == meta.min
                    ? const SizedBox.shrink()
                    : Text(NumberFormat.compact().format(v), style: muted),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => th.colorScheme.inverseSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${money(s.y, currency)}\n${dateFmt.format(pts[s.x.round()].time)}',
                    TextStyle(color: th.colorScheme.onInverseSurface, fontSize: 12),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].close)],
              isCurved: true,
              curveSmoothness: 0.15,
              barWidth: 2,
              color: color,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Price', style: th.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(width: 10),
                if (change != null) ...[
                  ChangePill(change),
                  const SizedBox(width: 6),
                  Text('over ${range.label}', style: muted),
                ],
                const Spacer(),
                SegmentedButton<ChartRange>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [for (final r in ChartRange.values) ButtonSegment(value: r, label: Text(r.label))],
                  selected: {range},
                  onSelectionChanged: (s) => onRange(s.first),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(height: 220, child: chart),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700));
}

class _FiguresCard extends StatelessWidget {
  const _FiguresCard({required this.p});
  final StockProfile p;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final figures = <(String, String, String)>[
      ('Market cap', _compact(p.marketCap, p.currency), 'Total value of all shares'),
      ('P/E', _num(p.trailingPE, digits: 1), 'Price ÷ last 12 months\' earnings per share'),
      ('Forward P/E', _num(p.forwardPE, digits: 1), 'Price ÷ expected earnings for next year'),
      ('EPS', _num(p.eps), 'Earnings per share, last 12 months'),
      (
        'Dividend yield',
        p.dividendYield == null ? 'None' : _num(p.dividendYield, suffix: '%'),
        'Yearly dividend ÷ price',
      ),
      ('Beta', _num(p.beta), 'Above 1: moves more than the market'),
      ('Profit margin', _num(p.profitMargin, digits: 1, suffix: '%'), 'Net profit ÷ revenue'),
      (
        'Revenue growth',
        p.revenueGrowth == null ? '—' : '${p.revenueGrowth! >= 0 ? '+' : ''}${_num(p.revenueGrowth, digits: 1)}%',
        'Last quarter versus a year earlier',
      ),
      ('Debt / equity', p.debtToEquity == null ? '—' : _num(p.debtToEquity! / 100), 'Debt ÷ shareholders\' equity'),
    ];
    final lo = p.low52, hi = p.high52;
    final pos = lo == null || hi == null || hi <= lo ? null : ((p.price - lo) / (hi - lo)).clamp(0.0, 1.0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle('Key figures'),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final perRow = box.maxWidth > 480 ? 3 : 2;
                final w = (box.maxWidth - 12 * (perRow - 1)) / perRow;
                return Wrap(
                  spacing: 12,
                  runSpacing: 14,
                  children: [
                    for (final f in figures)
                      SizedBox(
                        width: w,
                        child: Tooltip(
                          message: f.$3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(f.$1, style: muted),
                              const SizedBox(height: 2),
                              Text(
                                f.$2,
                                style: th.textTheme.titleSmall!.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (pos != null) ...[
              const SizedBox(height: 18),
              Text('52-week range', style: muted),
              const SizedBox(height: 6),
              LayoutBuilder(
                builder: (context, box) {
                  return SizedBox(
                    height: 14,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 5,
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [lossColor, Colors.amber, gainColor]),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Positioned(
                          left: pos * (box.maxWidth - 14),
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: th.colorScheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(color: th.colorScheme.onSurface, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(money(lo, p.currency), style: muted),
                  const Spacer(),
                  Text('${(pos * 100).round()}% of the way up', style: muted),
                  const Spacer(),
                  Text(money(hi, p.currency), style: muted),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AnalystsCard extends StatelessWidget {
  const _AnalystsCard({required this.p});
  final StockProfile p;

  static const _trendLabels = ['Strong buy', 'Buy', 'Hold', 'Sell', 'Strong sell'];
  static final _trendColors = [
    const Color(0xFF15803D),
    const Color(0xFF4ADE80),
    Colors.amber,
    const Color(0xFFF87171),
    lossColor,
  ];

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final trend = p.trend;
    final total = trend?.fold<int>(0, (a, b) => a + b) ?? 0;
    final up = p.upside;
    final ratingColor = switch (p.rating) {
      'strong_buy' || 'buy' => gainColor,
      'hold' => Colors.amber.shade800,
      'underperform' || 'sell' => lossColor,
      _ => th.colorScheme.onSurfaceVariant,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle('What analysts say'),
            const SizedBox(height: 12),
            if (p.analysts == 0 && trend == null)
              Text('No analyst coverage for this listing.', style: muted)
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    p.ratingLabel,
                    style: th.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700, color: ratingColor),
                  ),
                  const SizedBox(width: 8),
                  if (p.analysts > 0) Text('${p.analysts} analysts', style: muted),
                ],
              ),
              if (p.targetMean != null) ...[
                const SizedBox(height: 10),
                Text('12-month price target', style: muted),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      money(p.targetMean, p.currency),
                      style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 8),
                    if (up != null) ChangePill(up),
                  ],
                ),
                if (p.targetLow != null && p.targetHigh != null)
                  Text('Range ${money(p.targetLow, p.currency)} – ${money(p.targetHigh, p.currency)}', style: muted),
              ],
              if (trend != null && total > 0) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          if (trend[i] > 0)
                            Expanded(
                              flex: trend[i],
                              child: Container(color: _trendColors[i]),
                            ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < 5; i++)
                      if (trend[i] > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(color: _trendColors[i], shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text('${_trendLabels[i]} ${trend[i]}', style: muted),
                          ],
                        ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AiCard extends StatelessWidget {
  const _AiCard({required this.p, required this.c, required this.openSettings});
  final StockProfile p;
  final PortfolioController c;
  final VoidCallback openSettings;

  Future<void> _followAt(BuildContext context, double price) async {
    await c.follow(p.symbol, name: p.name, currency: p.currency);
    await c.setBuyAlert(p.symbol, double.parse(price.toStringAsFixed(2)));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          "Following ${p.symbol}. You'll get a notification when it drops under ${money(price, p.currency)}.",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final a = c.analyses[p.symbol];
    final busy = c.analyzing.contains(p.symbol);
    final error = c.analysisErrors[p.symbol];
    final hasKey = c.settings.anthropicApiKey.trim().isNotEmpty;
    final owned = c.holdingOf(p.symbol) != null;

    final button = !hasKey
        ? FilledButton.icon(
            onPressed: openSettings,
            icon: const Icon(Icons.key, size: 18),
            label: const Text('Add API key'),
          )
        : FilledButton.icon(
            onPressed: busy ? null : () => c.analyzeStock(p),
            icon: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome, size: 18),
            label: Text(busy ? 'Analyzing…' : (a == null ? 'Analyze with AI' : 'Analyze again')),
          );

    final children = <Widget>[
      Row(
        children: [
          Icon(Icons.auto_awesome, size: 20, color: th.colorScheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: _SectionTitle('AI analysis')),
          if (a != null) Text('${DateFormat('d MMM, HH:mm').format(a.createdAt)}  ', style: muted),
          button,
        ],
      ),
    ];

    if (busy) {
      children.addAll([
        const SizedBox(height: 12),
        Text(
          'Claude is reading the figures and searching the latest news about ${p.name}. '
          'This usually takes about a minute.',
        ),
      ]);
    }
    if (error != null) {
      children.addAll([
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: th.colorScheme.errorContainer, borderRadius: BorderRadius.circular(10)),
          child: Text(error, style: TextStyle(color: th.colorScheme.onErrorContainer)),
        ),
      ]);
    }
    if (a == null && !busy && error == null) {
      children.addAll([
        const SizedBox(height: 8),
        Text(
          hasKey
              ? 'Claude reads the figures above, searches the latest news and earnings for ${p.name}, and gives a verdict '
                    'with strengths, risks, a fair-value estimate and a price worth buying at.'
              : 'Add your Anthropic API key in Settings to get an AI analysis of this stock.',
          style: muted,
        ),
      ]);
    }

    if (a != null) {
      final (vColor, vIcon) = switch (a.verdict) {
        'BUY' => (gainColor, Icons.trending_up),
        'SELL' => (lossColor, Icons.trending_down),
        _ => (Colors.amber.shade800, Icons.pause_circle_outline),
      };
      final cur = a.currency.isEmpty ? p.currency : a.currency;
      double? vsPrice(double? v) => v == null || p.price == 0 ? null : (v / p.price - 1) * 100;

      children.addAll([
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: vColor, borderRadius: BorderRadius.circular(20)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(vIcon, size: 16, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(
                    a.verdictLabel(owned: owned),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.headline, style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (a.risk.isNotEmpty) '${a.risk[0].toUpperCase()}${a.risk.substring(1)} risk',
                      if (a.confidence != null) 'Confidence ${a.confidence}%',
                      if (a.horizon.isNotEmpty) a.horizon,
                    ].join(' · '),
                    style: muted,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SelectableText(a.summary, style: th.textTheme.bodyMedium!.copyWith(height: 1.45)),
        if (a.fairValue != null || a.buyBelow != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (a.fairValue != null)
                _Fact(
                  label: 'Fair value estimate',
                  value: money(a.fairValue, cur),
                  trailing: ChangePill(vsPrice(a.fairValue)),
                ),
              if (a.buyBelow != null)
                _Fact(
                  label: 'Attractive below',
                  value: money(a.buyBelow, cur),
                  trailing: ChangePill(vsPrice(a.buyBelow)),
                ),
              if (a.buyBelow != null)
                OutlinedButton.icon(
                  onPressed: () => _followAt(context, a.buyBelow!),
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: Text('Alert me under ${money(a.buyBelow, cur)}'),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final strengths = _Bullets(
              title: 'Strengths',
              icon: Icons.add_circle,
              color: gainColor,
              items: a.strengths,
            );
            final risks = _Bullets(title: 'Risks', icon: Icons.remove_circle, color: lossColor, items: a.risks);
            return box.maxWidth > 640
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: strengths),
                      const SizedBox(width: 20),
                      Expanded(child: risks),
                    ],
                  )
                : Column(children: [strengths, const SizedBox(height: 12), risks]);
          },
        ),
        if (a.news.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Recent news', style: th.textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final n in a.news)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: switch (n.impact) {
                          'positive' => gainColor,
                          'negative' => lossColor,
                          _ => th.colorScheme.outline,
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(width: 86, child: Text(n.date, style: muted)),
                  Expanded(child: Text(n.title)),
                ],
              ),
            ),
        ],
        if (a.sources.isNotEmpty)
          Theme(
            data: th.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Sources (${a.sources.length})', style: th.textTheme.labelLarge),
              children: [
                for (final s in a.sources)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(s, style: muted),
                  ),
              ],
            ),
          ),
      ]);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.trailing});
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: th.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: th.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        ],
      ),
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets({required this.title, required this.icon, required this.color, required this.items});
  final String title;
  final IconData icon;
  final Color color;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: th.textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        for (final s in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, size: 15, color: color),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(s, style: th.textTheme.bodyMedium!.copyWith(height: 1.35))),
              ],
            ),
          ),
      ],
    );
  }
}

class _AboutCard extends StatefulWidget {
  const _AboutCard({required this.p});
  final StockProfile p;

  @override
  State<_AboutCard> createState() => _AboutCardState();
}

class _AboutCardState extends State<_AboutCard> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    final facts = [
      if (p.sector.isNotEmpty) 'Sector: ${p.sector}',
      if (p.industry.isNotEmpty) 'Industry: ${p.industry}',
      if (p.employees != null) '${NumberFormat.decimalPattern().format(p.employees)} employees',
      if (p.website.isNotEmpty) p.website.replaceFirst(RegExp(r'^https?://(www\.)?'), ''),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle('About'),
            const SizedBox(height: 4),
            if (facts.isNotEmpty) Text(facts.join(' · '), style: muted),
            if (p.summary.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                p.summary,
                maxLines: _more ? null : 4,
                overflow: _more ? null : TextOverflow.ellipsis,
                style: th.textTheme.bodyMedium!.copyWith(height: 1.45),
              ),
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => setState(() => _more = !_more),
                child: Text(_more ? 'Show less' : 'Show more'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
