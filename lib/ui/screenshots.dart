import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pasteboard/pasteboard.dart';

import '../models/position.dart';
import '../services/ai_advisor.dart';

/// Fills a form from a broker screenshot. The image is only held in memory
/// while Claude reads it; nothing is saved.
class ScreenshotReader extends StatefulWidget {
  const ScreenshotReader({super.key, required this.apiKey, required this.onTrades, this.label = 'Fill in from a screenshot'});

  final String apiKey;
  final String label;
  final ValueChanged<List<ExtractedTrade>> onTrades;

  @override
  State<ScreenshotReader> createState() => _ScreenshotReaderState();
}

class _ScreenshotReaderState extends State<ScreenshotReader> {
  bool _reading = false;
  String? _error;

  bool get _hasKey => widget.apiKey.trim().isNotEmpty;

  Future<void> _read(Future<Uint8List?> Function() load) async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final bytes = await load();
      if (bytes == null) return;
      final trades = await readTradesFromImage(widget.apiKey, bytes);
      if (mounted) widget.onTrades(trades);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _paste() => _read(() async {
        final img = await Pasteboard.image;
        if (img == null && mounted) {
          setState(() => _error = 'No image on the clipboard. Take one with ⌘⇧⌃4 (copies to the clipboard), then paste.');
        }
        return img;
      });

  Future<void> _pick() => _read(() async {
        final files = await FilePicker.pickFiles(
          dialogTitle: 'Choose a screenshot',
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'tiff'],
        );
        final path = files.firstOrNull?.path;
        return path == null ? null : File(path).readAsBytes();
      });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 10),
      decoration: BoxDecoration(
        color: th.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome, size: 16, color: th.colorScheme.primary),
          const SizedBox(width: 6),
          Text(widget.label, style: th.textTheme.labelLarge),
          const Spacer(),
          if (_reading) ...[
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 8),
            Text('Reading…', style: muted),
            const SizedBox(width: 8),
          ],
          TextButton.icon(
            onPressed: !_hasKey || _reading ? null : _paste,
            icon: const Icon(Icons.content_paste, size: 16),
            label: const Text('Paste'),
          ),
          TextButton.icon(
            onPressed: !_hasKey || _reading ? null : _pick,
            icon: const Icon(Icons.image_outlined, size: 16),
            label: const Text('Choose image'),
          ),
        ]),
        Text(
          _hasKey
              ? 'Claude reads the trades from the image to fill in the form. The image is not saved.'
              : 'Add an Anthropic API key in Settings to fill in the form from a screenshot.',
          style: muted,
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(_error!, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.error)),
        ],
      ]),
    );
  }
}

/// Reads every trade in a screenshot with Claude. The image is not stored.
Future<List<ExtractedTrade>> readTradesFromImage(String apiKey, Uint8List bytes) async {
  // Claude accepts images up to 5 MB; 1600 px keeps text readable and the upload small.
  final png = await _toPng(bytes, maxSide: 1600);
  return AiAdvisor(apiKey).readTrades(png);
}

/// Decodes any image format Flutter can read and re-encodes it as PNG,
/// scaled down so the longest side is at most [maxSide] pixels.
Future<Uint8List> _toPng(Uint8List bytes, {required int maxSide}) async {
  final probe = await ui.instantiateImageCodec(bytes);
  final first = (await probe.getNextFrame()).image;
  final w = first.width, h = first.height;
  ui.Image img = first;
  if (w > maxSide || h > maxSide) {
    first.dispose();
    final scale = maxSide / (w > h ? w : h);
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: (w * scale).round(), targetHeight: (h * scale).round());
    img = (await codec.getNextFrame()).image;
  }
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (data == null) throw Exception('Could not read this image');
  return data.buffer.asUint8List();
}
