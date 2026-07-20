import '../repositories/app_repository.dart';
import '../utils/app_constants.dart';

class SeedService {
  SeedService(this.repository);

  final AppRepository repository;

  Future<void> seedIfNeeded() async {
    final settings = await repository.getSettings();
    if (settings.name.isEmpty) {
      await repository.saveSettings(
        settings.copyWith(name: AppConstants.appName),
      );
    }
  }
}
