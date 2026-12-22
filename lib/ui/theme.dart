import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const gainColor = Color(0xFF16A34A);
const lossColor = Color(0xFFDC2626);
const _seed = Color(0xFF4F46E5);

Color changeColor(BuildContext context, double? v) {
  if (v == null || v.abs() < 0.005) return Theme.of(context).colorScheme.onSurfaceVariant;
  return v > 0 ? gainColor : lossColor;
}

ThemeData buildTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: b);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: b == Brightness.light ? const Color(0xFFF6F7FB) : const Color(0xFF0F1117),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: b == Brightness.light ? Colors.white : const Color(0xFF181B24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      isDense: true,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
    ),
  );
}

final _money = NumberFormat('#,##0.00');
final _signedMoney = NumberFormat('+#,##0.00;-#,##0.00');
final _signedPct = NumberFormat('+0.00;-0.00');
final _qty = NumberFormat('#,##0.########');
final _date = DateFormat('d MMM yyyy');
final _dateTime = DateFormat('d MMM yyyy, HH:mm');

String money(num? v, [String currency = '']) =>
    v == null ? '—' : '${_money.format(v)}${currency.isEmpty ? '' : ' $currency'}';
String signedMoney(num? v, [String currency = '']) =>
    v == null ? '—' : '${_signedMoney.format(v)}${currency.isEmpty ? '' : ' $currency'}';
String signedPct(num? v) => v == null ? '—' : '${_signedPct.format(v)}%';
String qty(num v) => _qty.format(v);
String date(DateTime? d) => d == null ? '—' : _date.format(d);

/// Date with the time when one was recorded (imports and screenshots have it).
String dateTime(DateTime? d) =>
    d == null ? '—' : (d.hour == 0 && d.minute == 0 ? _date.format(d) : _dateTime.format(d));

/// A small rounded label showing a percentage change in green or red.
class ChangePill extends StatelessWidget {
  const ChangePill(this.value, {super.key, this.large = false});
  final double? value;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final c = changeColor(context, value);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8, vertical: large ? 4 : 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(
        signedPct(value),
        style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: large ? 14 : 12, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
