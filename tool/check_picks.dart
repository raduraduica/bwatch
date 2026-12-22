// ignore_for_file: avoid_print
import 'package:bwatch/services/market_picks.dart';

Future<void> main() async {
  final sw = Stopwatch()..start();
  final picks = await MarketPicksService().load(marketUniverse);
  for (final p in picks) {
    print('${p.ticker.padRight(8)} ${p.name.padRight(28)} ${p.risk.name.padRight(7)} beta ${p.beta?.toStringAsFixed(2)} '
        '${p.expectedReturn.toStringAsFixed(1)}%  ${p.price} -> ${p.target} ${p.currency} (${p.analysts}, ${p.rating})');
  }
  print('${picks.length} picks in ${sw.elapsedMilliseconds} ms');
}
