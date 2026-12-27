import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'logo_plate.dart';

/// A team logo from the internet: the first of [urls] that loads, else
/// [fallback]. The logo stands on a white plate, the fallback does not.
class NetworkAvatar extends StatefulWidget {
  final List<String> urls;
  final Widget fallback;
  const NetworkAvatar({super.key, required this.urls, required this.fallback});

  @override
  State<NetworkAvatar> createState() => _NetworkAvatarState();
}

class _NetworkAvatarState extends State<NetworkAvatar> {
  int _i = 0;

  @override
  void didUpdateWidget(covariant NetworkAvatar old) {
    super.didUpdateWidget(old);
    if (old.urls.first != widget.urls.first) _i = 0;
  }

  void _next() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _i++);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_i >= widget.urls.length) return widget.fallback;
    if (kIsWeb) {
      // The Blue Alliance and FTCScout do not allow other websites to
      // download their logos (no CORS headers), so on the web the logo is
      // shown with a plain <img> element, which needs no permission.
      return Image.network(
        widget.urls[_i],
        key: ValueKey(widget.urls[_i]),
        fit: BoxFit.contain,
        frameBuilder: (context, child, frame, sync) => frame == null
            ? widget.fallback
            : LogoPlate.frame(context, child, frame, sync),
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        errorBuilder: (_, __, ___) {
          _next();
          return widget.fallback;
        },
      );
    }
    return CachedNetworkImage(
      imageUrl: widget.urls[_i],
      imageBuilder: (context, provider) =>
          LogoPlate(child: Image(image: provider, fit: BoxFit.contain)),
      errorWidget: (_, __, ___) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _i++);
        });
        return widget.fallback;
      },
      placeholder: (_, __) => widget.fallback,
    );
  }
}
