// ignore_for_file: avoid_print
import 'package:bwatch/services/price_service.dart';

Future<void> main(List<String> args) async {
  final s = PriceService();
  for (final t in args.isEmpty ? ['AAPL', 'SAP.DE', 'VUSA.L', 'NOPE123'] : args) {
    try {
      final q = await s.quote(t);
      print('$t: ${q.price} ${q.currency} prev=${q.previousClose} hist=${q.history.length} name=${q.name}');
    } catch (e) {
      print('$t: ERROR $e');
    }
  }
  print('USD->EUR: ${await s.fxRate('USD', 'EUR')}');
}
