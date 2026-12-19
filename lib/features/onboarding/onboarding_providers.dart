import 'package:afc_studymate/data/services/app_bootstrap_service.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The in-memory onboarding status used by the router.
///
/// Bootstrap loads the persisted value before the router is created. Completing
/// onboarding updates this provider immediately so navigation never waits for
/// database, preferences, or notification setup work.
final onboardingCompletedProvider = StateProvider<bool>((ref) {
  return !ref.read(appBootstrapServiceProvider).isFirstRun;
});
