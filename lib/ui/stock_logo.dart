import 'package:flutter/material.dart';

/// Company logo by ticker (Financial Modeling Prep's free logo images), in a
/// white circle. Falls back to the ticker's first letters while loading or
/// when no logo exists.
class StockLogo extends StatelessWidget {
  const StockLogo(this.ticker, {super.key, this.size = 40, this.badge});
  final String ticker;
  final double size;

  /// Small icon in the bottom-right corner, e.g. buy/sell arrows.
  final Widget? badge;

  static String urlFor(String ticker) =>
      'https://financialmodelingprep.com/image-stock/${Uri.encodeComponent(ticker.toUpperCase())}.png';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = Container(
      color: scheme.primaryContainer,
      alignment: Alignment.center,
      child: Text(
        ticker.substring(0, ticker.length.clamp(0, 2)),
        style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700, fontSize: size * 0.32),
      ),
    );
    final logo = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        urlFor(ticker),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, sync) =>
            frame == null && !sync ? initials : Padding(padding: EdgeInsets.all(size * 0.16), child: child),
        errorBuilder: (context, error, stack) => initials,
      ),
    );
    if (badge == null) return logo;
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: Stack(children: [
        logo,
        Positioned(right: 0, bottom: 0, child: badge!),
      ]),
    );
  }
}
