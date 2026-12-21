# PayFlow — normes de développement

Ces règles s'appliquent à toute évolution et correction du projet.

- Préserver les parcours existants, les contrats API et les opérations financières en cours ; ne pas réécrire leurs snapshots.
- Respecter la séparation Europe→Afrique / Afrique→Europe, des couches métier et des adapters d'intégration.
- Ne pas introduire de secret, de numéro complet de carte, de CVV ni de données personnelles dans les logs ou les fixtures.
- Le serveur est l'autorité pour la cotation, les taux, les frais, les limites, l'éligibilité des corridors et les moyens de paiement. Le frontend ne produit que des estimations.
- Contrôler l'identité, l'appartenance des ressources et les autorisations côté serveur. Les appels financiers doivent être idempotents, traçables et résistants aux reprises.
- Ne jamais activer un partenaire, un moyen de paiement ni des opérations réelles sans validation de la disponibilité, des conditions et de la recette sandbox.
- Préserver le backend et le front web gestionnaire indépendants du backend client. Aucun endpoint gestionnaire ne doit être exposé au client public.
- Ajouter des tests de non-régression, vérifier la compilation et distinguer tests réellement exécutés et tests à exécuter. Ne pas annoncer une validation de production non réalisée.
- Toute évolution fonctionnelle ou technique doit mettre à jour les documents fonctionnels, techniques et le cahier des charges gestionnaire concernés ; mettre également à jour le projet de conditions d'utilisation si une règle utilisateur est modifiée.
- Utiliser une branche dédiée, commits explicitement nommés, aucune fusion ou action de production non autorisée ; documenter les migrations et leur ordre.

## Frontend
- Flutter, Provider, architecture domain/data/presentation ; aucun appel HTTP directement dans les widgets.
- Respecter le design PayFlow, localisations, accessibilité, thèmes, chargements et erreurs lisibles sur iOS/Android.
- Tester rapidité de saisie, valeurs limites, changements de bénéficiaire/operator, navigation et mode sombre.
