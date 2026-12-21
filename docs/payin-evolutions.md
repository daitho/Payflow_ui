# PayFlow — Front Flutter — PF-EVO 01–06
La politique des moyens d'encaissement est fournie par le backend. Pour installer,
utiliser le backend de la même branche et sa migration `docs/sql/payin-capabilities.sql`.
Le calcul local exact est seulement une estimation, à partir du taux authentifié
et limité dans le temps ; la cotation financière demeure côté serveur. Les choix
opérateur Mobile Money et cartes sont gérés par repositories et ViewModels Provider.
Nouveaux libellés FR/EN/ES/ZH/HI. Les moyens de paiement en cours conservent leurs
références. Le pays et le corridor sont gérés côté serveur, pas sur le mobile.
Les cartes Afrique ne sont pas activées ; Flutterwave n'est pas intégré ici.
Recette avant merge : `flutter gen-l10n`, `flutter analyze`, `flutter test`, essais
réels sur appareils iOS/Android en sandbox. Voir le contrat détaillé dans le backend.
