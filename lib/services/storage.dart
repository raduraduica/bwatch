import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/position.dart';

class Settings {
  Settings({
    this.alertPercent = 10,
    this.refreshMinutes = 15,
    this.baseCurrency = 'EUR',
    this.anthropicApiKey = '',
    this.budget = 1000,
    this.riskProfile = 'balanced',
    this.watchlist = '',
    this.showDock = true,
    Set<String>? hiddenTickers,
  }) : hiddenTickers = hiddenTickers ?? {};

  double alertPercent;
  int refreshMinutes;
  String baseCurrency;
  String anthropicApiKey;
  double budget;
  String riskProfile;
  String watchlist;
  bool showDock;

  /// Stocks hidden by the filter on the Portfolio and Transactions pages.
  Set<String> hiddenTickers;

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    return Settings(
      alertPercent: p.getDouble('alertPercent') ?? 10,
      refreshMinutes: p.getInt('refreshMinutes') ?? 15,
      baseCurrency: p.getString('baseCurrency') ?? 'EUR',
      anthropicApiKey: p.getString('anthropicApiKey') ?? '',
      budget: p.getDouble('budget') ?? 1000,
      riskProfile: p.getString('riskProfile') ?? 'balanced',
      watchlist: p.getString('watchlist') ?? '',
      showDock: p.getBool('showDock') ?? true,
      hiddenTickers: (p.getStringList('hiddenTickers') ?? const []).toSet(),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('alertPercent', alertPercent);
    await p.setInt('refreshMinutes', refreshMinutes);
    await p.setString('baseCurrency', baseCurrency);
    await p.setString('anthropicApiKey', anthropicApiKey);
    await p.setDouble('budget', budget);
    await p.setString('riskProfile', riskProfile);
    await p.setString('watchlist', watchlist);
    await p.setBool('showDock', showDock);
    await p.setStringList('hiddenTickers', hiddenTickers.toList()..sort());
  }
}

/// Keeps positions, imported-row keys and the last AI advice in one JSON file
/// under ~/Library/Containers/com.radu.bwatch/Data/Library/Application Support.
class PortfolioStore {
  File? _file;

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return _file = File('${dir.path}/portfolio.json');
  }

  Future<({List<Position> positions, Set<String> importedKeys, Advice? advice})> load() async {
    final f = await _getFile();
    if (!await f.exists()) return (positions: <Position>[], importedKeys: <String>{}, advice: null);
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return (
        positions: ((j['positions'] ?? []) as List)
            .map((e) => Position.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        importedKeys: ((j['importedKeys'] ?? []) as List).map((e) => e.toString()).toSet(),
        advice: j['advice'] == null ? null : Advice.fromJson(Map<String, dynamic>.from(j['advice'] as Map)),
      );
    } catch (_) {
      // Keep a copy of an unreadable file instead of overwriting it.
      await f.copy('${f.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}');
      return (positions: <Position>[], importedKeys: <String>{}, advice: null);
    }
  }

  Future<void> save(List<Position> positions, Set<String> importedKeys, Advice? advice) async {
    final f = await _getFile();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'positions': positions.map((p) => p.toJson()).toList(),
      'importedKeys': importedKeys.toList(),
      'advice': advice?.toJson(),
    }));
    await tmp.rename(f.path);
  }
}
