import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';

void main() {
  test('ARC-008 realtime reconnect backs off, caps and jitters', () {
    expect(realtimeReconnectDelay(0, 0.5), const Duration(seconds: 2));
    expect(realtimeReconnectDelay(1, 0.5), const Duration(seconds: 4));
    expect(realtimeReconnectDelay(2, 0.5), const Duration(seconds: 8));
    expect(realtimeReconnectDelay(4, 0.5), const Duration(seconds: 30));
    expect(realtimeReconnectDelay(50, 0.5), const Duration(seconds: 30));
    expect(realtimeReconnectDelay(0, 0), const Duration(milliseconds: 1600));
    expect(realtimeReconnectDelay(0, 1), const Duration(milliseconds: 2400));
    expect(realtimeReconnectDelay(-3, 0.5), const Duration(seconds: 2));
  });
}
