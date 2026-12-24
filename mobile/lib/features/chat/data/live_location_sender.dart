import 'dart:async';

import '../../../api.dart';
import '../../travel/travel.dart';
import 'chat_records.dart';

/// Sends the device position for a live location while the app is open. The
/// server ends the share on its own, so nothing has to run in the background.
abstract final class LiveLocationSender {
  static const interval = Duration(seconds: 30);
  static final _running = <(Api, int), Timer>{};

  static void keep(Api api, int messageId, DateTime expiresAt) {
    if (_running.containsKey((api, messageId))) return;
    final epoch = api.generation;
    var busy = false;
    _running[(api, messageId)] = Timer.periodic(interval, (_) async {
      if (api.generation != epoch || !DateTime.now().isBefore(expiresAt)) {
        return stop(api, messageId);
      }
      if (busy) return;
      busy = true;
      try {
        final point = await devicePoint();
        // Sharing may have been stopped while the position was read.
        if (point == null ||
            api.generation != epoch ||
            !_running.containsKey((api, messageId))) {
          return;
        }
        await ChatRecords(
          api,
        ).updateLocation(messageId, point.latitude, point.longitude);
      } on ApiError catch (error) {
        if (const [403, 404, 409].contains(error.status)) stop(api, messageId);
      } catch (_) {
        // Without a network the next turn sends the newer position.
      } finally {
        busy = false;
      }
    });
  }

  static void stop(Api api, int messageId) =>
      _running.remove((api, messageId))?.cancel();
}
