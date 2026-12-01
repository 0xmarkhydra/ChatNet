import 'dart:js_interop';

import 'package:flutter/widgets.dart';

extension type _GlassElement(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
}

// Paint the PWA glass on a browser layer between the page and Flutter controls.
// Geometry is owned by the Flutter shell so the hit targets stay aligned.
Widget navigationGlass() => IgnorePointer(
  child: HtmlElementView.fromTagName(
    tagName: 'div',
    onElementCreated: (element) {
      final glass = _GlassElement(element as JSObject);
      glass.setAttribute('aria-hidden', 'true');
      glass.setAttribute('style', '''
        width: 100%; height: 100%; pointer-events: none;
        box-sizing: border-box;
        border: 1px solid rgba(255, 255, 255, .45);
        border-radius: 28px;
        background: rgba(255, 255, 255, .32);
        box-shadow: 0 6px 22px rgba(17, 24, 39, .12), inset 0 1px 0 rgba(255, 255, 255, .5);
        -webkit-backdrop-filter: blur(12px) saturate(135%);
        backdrop-filter: blur(12px) saturate(135%);
      ''');
    },
  ),
);
