/// Detects the control frame sent by ChatNet's authenticated event stream.
/// Instantiate one detector per HTTP response and never flush it at EOF.
final class SessionRevocationFrame {
  static final _emptyObject = RegExp(r'^[ \t]*\{[ \t]*\}[ \t]*$');

  bool _eventSeen = false;
  bool _dataSeen = false;
  bool _matchesEvent = false;
  bool _emptyData = false;

  /// Accepts one decoded line without its line terminator.
  bool addLine(String line) {
    if (line.isEmpty) {
      final revoked = _matchesEvent && _emptyData;
      _eventSeen = _dataSeen = _matchesEvent = _emptyData = false;
      return revoked;
    }

    // Only accept the server's single event field and single data field.
    // Repeated fields are ambiguous for this control frame; fail closed.
    if (line == 'event' || line.startsWith('event:')) {
      _matchesEvent =
          !_eventSeen &&
          (line == 'event: session-revoked' || line == 'event:session-revoked');
      _eventSeen = true;
    } else if (line == 'data' || line.startsWith('data:')) {
      _emptyData =
          !_dataSeen &&
          line.length > 5 &&
          _emptyObject.hasMatch(line.substring(5));
      _dataSeen = true;
    }

    return false;
  }
}
