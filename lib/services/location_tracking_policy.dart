import 'package:flutter/widgets.dart';

/// Décide si le suivi de position peut continuer quand l'application n'est plus
/// au premier plan.
///
/// Règle métier : le suivi permanent est **arrêté** par défaut. Deux exceptions
/// seulement, et elles exigent un consentement explicite :
///
/// * une mission est en cours (`accepted`, `en_route`, `in_progress`) ;
/// * le dépanneur a accepté le partage continu *et* cette mission est active.
///
/// Le consentement est mémorisé par utilisateur dans `SharedPreferences` et
/// révocable à tout moment depuis l'écran de mission.
class LocationTrackingPolicy {
  LocationTrackingPolicy({
    required this.userId,
    required this.ongoingMissionIds,
    required this.consented,
  });

  final String userId;

  /// Missions actives où l'utilisateur est client ou dépanneur affecté.
  final Set<String> ongoingMissionIds;

  /// Consentement explicite au partage continu en arrière-plan.
  final bool consented;

  bool get hasOngoingMission => ongoingMissionIds.isNotEmpty;

  /// Le suivi en arrière-plan est-il autorisé ?
  bool get backgroundAllowed => consented && hasOngoingMission;

  /// Le suivi doit-il s'arrêter à l'entrée en arrière-plan ?
  bool backgroundMustStop() => !backgroundAllowed;

  /// Positions envoyées par minute selon l'état de l'application.
  Duration get interval => backgroundAllowed
      ? const Duration(seconds: 60)
      : const Duration(seconds: 120);
}

/// Observe le cycle de vie de l'application et coupe le suivi en arrière-plan.
///
/// Sur iOS comme sur Android, aucune position n'est demandée quand l'app passe en
/// arrière-plan sans consentement : la permission « toujours » n'est donc jamais
/// sollicitée inutilement.
mixin BackgroundLocationPause<T extends StatefulWidget> on State<T> {
  bool _paused = false;

  /// À surcharger : vrai seulement si une mission active et un consentement.
  bool get allowBackgroundTracking => false;

  /// Appelé quand le suivi doit reprendre (retour au premier plan).
  void onResumeTracking();

  /// Appelé quand le suivi doit s'arrêter (passage en arrière-plan).
  void onPauseTracking();

  /// À appeler depuis `initState` de la classe hôte après enregistrement de
  /// l'observateur (`WidgetsBinding.instance.addObserver(this)`).
  void onLifecycleState(AppLifecycleState state) {
    final background = state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden;

    if (background && !allowBackgroundTracking) {
      if (!_paused) {
        _paused = true;
        onPauseTracking();
      }
      return;
    }
    if (!background && _paused) {
      _paused = false;
      onResumeTracking();
    }
  }

  /// Vrai tant que le suivi est suspendu.
  bool get trackingPaused => _paused;

  /// Vrai si le suivi doit reprendre (utilisé par les tests).
  bool get trackingResumed => !_paused;
}
