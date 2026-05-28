import 'package:geolocator/geolocator.dart';

class LocationService {
  Future<LocationResult> currentLocationLink() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const LocationResult.error(
        'Ative a localização do aparelho para usar esta função.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      return const LocationResult.error(
        'Permissão de localização negada. Você ainda pode colar um link do Google Maps.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      return const LocationResult.error(
        'Permissão de localização bloqueada. Libere nas configurações do Android.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    return LocationResult.success(
      'https://www.google.com/maps/search/?api=1&query=${position.latitude},${position.longitude}',
    );
  }
}

class LocationResult {
  const LocationResult._({this.link, this.error});
  const LocationResult.success(String link) : this._(link: link);
  const LocationResult.error(String error) : this._(error: error);

  final String? link;
  final String? error;

  bool get isSuccess => link != null;
}
