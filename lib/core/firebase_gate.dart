/// Indique si `Firebase.initializeApp()` a réellement réussi.
/// Tant que [ready] est faux, aucun `Firebase*.instance` ne doit être lu.
class FirebaseGate {
  static bool ready = false;
  static String? failure;
}
