import 'package:geolocator/geolocator.dart';
import 'package:record/record.dart';

/// Reads what the phone allows, without asking for anything. A null answer
/// means this device cannot tell.
class AppPermissions {
  const AppPermissions();

  Future<bool?> location() async {
    try {
      return switch (await Geolocator.checkPermission()) {
        LocationPermission.always || LocationPermission.whileInUse => true,
        LocationPermission.unableToDetermine => null,
        _ => false,
      };
    } catch (_) {
      return null;
    }
  }

  Future<bool?> microphone() async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission(request: false);
    } catch (_) {
      return null;
    } finally {
      recorder.dispose().ignore();
    }
  }

  Future<bool> openSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }
}
