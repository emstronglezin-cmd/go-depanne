/// Indique si Supabase a réellement démarré.
/// Tant que [ready] est faux, aucun client Supabase ne doit être lu.
class BackendGate {
  static bool ready = false;
  static String? failure;
}
