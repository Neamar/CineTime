import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:cinetime/resources/_resources.dart';
import 'package:cinetime/services/app_service.dart';
import 'package:cinetime/utils/_utils.dart';
import 'package:flutter/material.dart';

/// Theater logo, on a tile of the logo's own background color: logos of any ratio fit without visible borders.
/// Displays a theater icon if there is no logo, or if it can't be loaded.
class TheaterLogo extends StatefulWidget {
  const TheaterLogo({super.key, required this.path});

  static const size = 52.0;
  static const _padding = 3.0;

  /// Logo path (see [Theater.poster]).
  final String? path;

  @override
  State<TheaterLogo> createState() => _TheaterLogoState();
}

class _TheaterLogoState extends State<TheaterLogo> {
  /// Background colors by logo path, so they are computed once (and available from the first frame).
  static final _backgroundColors = <String, Color>{};

  ImageProvider? _provider;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(_onImage, onError: _onError);
  Color? _backgroundColor;
  bool _hasFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TheaterLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path)
      _load();
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null || _hasFailed)
      return _buildFallback(context);

    // Logo is only displayed once its background is known, to avoid a color flash
    final backgroundColor = _backgroundColor;
    if (backgroundColor == null)
      return const SizedBox.square(dimension: TheaterLogo.size);

    return Container(
      width: TheaterLogo.size,
      height: TheaterLogo.size,
      padding: const EdgeInsets.all(TheaterLogo._padding),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppResources.borderRadiusTiny,
      ),
      child: Image(
        image: provider,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => _buildFallback(context),    // Color may be known while the image can't be loaded again (e.g. evicted from the cache, offline)
      ),
    );
  }

  Widget _buildFallback(BuildContext context) {
    return SizedBox.square(
      dimension: TheaterLogo.size,
      child: Icon(
        Icons.theaters_outlined,
        color: context.colorScheme.primary,
      ),
    );
  }

  void _load() {
    _stopListening();

    final path = widget.path;
    final url = path?.isNotEmpty == true ? AppService.api.getImageUrl(path, isThumbnail: true) : null;
    if (path == null || url == null) {
      _provider = null;
      _backgroundColor = null;
      _hasFailed = false;
      return;
    }

    _provider = CachedNetworkImageProvider(url);
    _backgroundColor = _backgroundColors[path];
    _hasFailed = false;

    // Colors are already known: the image widget does the loading, there is nothing to listen to
    if (_backgroundColor != null)
      return;

    // The configuration is not used by the provider, and its key only depends on the url:
    // the image widget then gets the very same (already decoded) image from the image cache.
    _stream = _provider!.resolve(ImageConfiguration.empty)..addListener(_listener);
  }

  void _stopListening() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    _stopListening();
    unawaited(_computeBackgroundColor(info, widget.path!));
  }

  void _onError(Object error, StackTrace? stackTrace) {
    _stopListening();
    if (mounted)
      setState(() => _hasFailed = true);
  }

  Future<void> _computeBackgroundColor(ImageInfo info, String path) async {
    try {
      final image = info.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final color = data == null ? Colors.white : _getBorderColor(data, image.width, image.height);
      _backgroundColors[path] = color;

      // Path may have changed while decoding
      if (mounted && widget.path == path)
        setState(() => _backgroundColor = color);
    } catch (e, s) {
      unawaited(reportError(e, s));
      if (mounted && widget.path == path)
        setState(() => _hasFailed = true);
    } finally {
      info.dispose();   // The stream gave this listener its own handle of the image, to release when done (the image cache keeps its own)
    }
  }

  /// Get the dominant color of the image border (1 px inside), ignoring transparent pixels.
  /// A border pixel alone is not reliable (rounded corners, logo touching the edge, compression noise).
  /// Returns white if there is no dominant color (gradient, photo), or if the border is mostly transparent.
  static Color _getBorderColor(ByteData data, int width, int height) {
    if (width < 3 || height < 3)
      return Colors.white;

    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

    // Colors are grouped (3 bits per channel) to absorb noise. Each group stores [count, sumR, sumG, sumB].
    final groups = <int, List<int>>{};
    var total = 0;
    var opaque = 0;

    void addPixel(int x, int y) {
      total++;
      final offset = (y * width + x) * 4;
      if (bytes[offset + 3] < 200)
        return;

      opaque++;
      final r = bytes[offset];
      final g = bytes[offset + 1];
      final b = bytes[offset + 2];
      final group = groups.putIfAbsent(((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5), () => [0, 0, 0, 0]);
      group[0]++;
      group[1] += r;
      group[2] += g;
      group[3] += b;
    }

    for (var x = 1; x < width - 1; x++) {
      addPixel(x, 1);
      addPixel(x, height - 2);
    }
    for (var y = 2; y < height - 2; y++) {
      addPixel(1, y);
      addPixel(width - 2, y);
    }

    if (opaque * 2 < total)
      return Colors.white;

    final dominant = groups.values.reduce((a, b) => a[0] >= b[0] ? a : b);
    if (dominant[0] * 2 < opaque)
      return Colors.white;

    final count = dominant[0];
    return Color.fromARGB(255, dominant[1] ~/ count, dominant[2] ~/ count, dominant[3] ~/ count);
  }
}
