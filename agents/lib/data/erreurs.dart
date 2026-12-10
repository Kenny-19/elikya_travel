// Messages d'erreur en français simple : un agent ne doit JAMAIS voir un message technique
// (« Invalid Refresh Token », « duplicate key value… », « JWT expired »…).
// Le message technique reste dans le journal (debugPrint) pour le dépannage.

/// Vrai si l'erreur veut dire « la session de connexion n'est plus valable » :
/// il faut alors revenir à l'écran de connexion (pas afficher d'erreur).
bool estSessionExpiree(String code, String message) {
  final m = message.toLowerCase();
  return code == 'PGRST301' ||
      code == 'PGRST303' ||
      code == 'refresh_token_not_found' ||
      code == 'refresh_token_already_used' ||
      code == 'session_not_found' ||
      code == 'session_expired' ||
      code == 'bad_jwt' ||
      m.contains('refresh token') ||
      m.contains('jwt expired') ||
      m.contains('invalid jwt') ||
      m.contains('session not found') ||
      m.contains('auth session missing');
}

/// Traduit une erreur de la base en une phrase claire, sans jargon.
String messageClair(String code, String message) {
  final m = message.toLowerCase();
  if (estSessionExpiree(code, message)) return 'Votre session a expiré. Reconnectez-vous pour continuer.';
  switch (code) {
    case '23505':
      return 'Cette information existe déjà : elle a sans doute déjà été enregistrée.';
    case '23P01':
      return 'Ce n’est pas possible : c’est déjà pris sur ces dates.';
    case '23503':
      return 'Ce n’est pas possible : cette information est liée à autre chose.';
    case '23502':
      return 'Il manque une information obligatoire.';
    case '23514':
    case '22P02':
    case '22003':
      return 'Une valeur n’est pas acceptée (montant, quantité ou date). Vérifiez la saisie.';
    case '42501':
      return 'Vous n’avez pas le droit de faire cette opération. Demandez à la direction.';
  }
  if (m.contains('row-level security') || m.contains('permission denied')) {
    return 'Vous n’avez pas le droit de faire cette opération. Demandez à la direction.';
  }
  return 'Une erreur est survenue. Réessayez ; si cela continue, prévenez la direction.';
}
