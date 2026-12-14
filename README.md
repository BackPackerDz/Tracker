# Tracker pour macOS

[![Tests macOS](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml/badge.svg)](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

Tracker affiche le temps passé dans chaque application et permet de le répartir entre vos projets. Il fonctionne sur le Mac, sans compte et sans service distant.

![Journée de démonstration dans Tracker](docs/jour.png)

## Essayer Tracker

La compilation nécessite macOS 14 ou une version ultérieure et une version récente de Xcode. La version locale a été vérifiée sur Apple Silicon avec Xcode 26.6. Le paquet Swift ne dépend d’aucune bibliothèque externe.

```sh
git clone https://github.com/BackPackerDz/Tracker.git
cd Tracker
./scripts/build.sh
open build/Tracker.app
```

Le script crée un paquet pour l’architecture du Mac, génère son icône et applique une signature locale ad hoc. Pour travailler dans Xcode, ouvrez `Package.swift`. Utilisez le paquet `.app` pour les notifications et l’accès facultatif à Chrome.

1. Choisissez **Explorer la démo** pour essayer une semaine fictive en mémoire. Vous pouvez y modifier les projets. En quittant la démo, vous retrouvez votre historique.
2. Choisissez **Démarrer le suivi**, passez quelques secondes dans une autre application, puis revenez dans Tracker. Le suivi ignore sa propre fenêtre. Le raccourci ⇧⌘T dans Tracker permet de suspendre ou de reprendre le suivi.
3. Cliquez sur un bloc ou une ligne du journal pour modifier son projet. Pour plusieurs activités, glissez sur la frise et choisissez un projet ou tapez un chiffre de 1 à 5. Les espaces entre les blocs ne sont pas facturés au projet.
4. Sous **Réglages → Règles**, associez une app, un domaine ou un mot-clé de titre à un projet. Une règle s’applique aux activités futures. Les exclusions ont priorité, puis les titres, les domaines et les apps. À critère égal, la règle la plus récente gagne.
5. Le minuteur permet de lancer une session de concentration ou une pause. La pause suspend le suivi. Autorisez les notifications pour recevoir un rappel lorsque Tracker est en arrière-plan.

Fermer la fenêtre laisse Tracker disponible dans la barre des menus. Quitter l’application arrête le suivi. Chaque lancement commence en pause.

[Voir la semaine en mode sombre](docs/semaine.png)

## Confidentialité

- **Par défaut**, seuls les horaires, les noms et identifiants d’applications et les projets sont enregistrés. Tracker ne réalise aucune capture d’écran et ne lit pas les touches frappées. Le délai d’inactivité par défaut est de cinq minutes. Il reste comptabilisé avant la suspension.
- **Chrome en option** demande une autorisation macOS dans Automatisation. Tracker lit l’adresse de l’onglet actif d’une fenêtre normale et ne garde que le domaine. Ce mode ignore les fenêtres privées et les pages internes. Quand l’option est désactivée, le navigateur est compté comme une application, quel que soit le type de fenêtre.
- **Titres en option** nécessite l’autorisation Accessibilité et une règle sur les titres. Le titre sert à la comparaison en mémoire. Le texte de vos règles est conservé. Pour Chrome, activez aussi les domaines. Les autres navigateurs ne sont pas distingués selon le type de fenêtre. Excluez ces applications si nécessaire.
- **Stockage** dans `~/Library/Application Support/Tracker/history.sqlite`. SQLite n’est pas chiffré séparément par Tracker. L’historique est conservé jusqu’à son effacement dans **Réglages → Confidentialité**. Les projets et les règles sont conservés lors de cet effacement.
- Les mesures sont des estimations. Les changements d’application déclenchent une observation et le suivi vérifie l’activité toutes les trois secondes, chaque seconde pendant un minuteur. Une courte transition d’onglet peut être omise. Les zones hachurées signalent du temps sans suivi.

## Vérifier les modifications

```sh
swift test
swift build
.build/debug/Tracker --check-preview
```

La dernière commande utilise des données fictives et écrit deux rendus dans `.build/`. GitHub Actions exécute les tests Swift et compile le paquet macOS à chaque modification proposée.

Deux vérifications locales supplémentaires sont disponibles.

- `.build/debug/Tracker --check-tracking` nécessite un bureau déverrouillé et une autre application active. Il mesure quelques secondes au premier plan dans une base en mémoire, vérifie la pause puis efface les activités. Il n’affiche aucun nom d’application.
- `.build/debug/Tracker --check-timer` laisse tourner une minute de concentration et une minute de pause, sans activer le suivi ni demander l’accès aux notifications.

Les calculs, les règles et SQLite sont dans `Sources/TrackerCore`. Les vues SwiftUI et les adaptateurs macOS sont dans `Sources/Tracker`.

## Contribuer

Pour signaler un problème, précisez votre version de macOS et les étapes pour le reproduire. Utilisez la démo pour vos captures. Ne joignez jamais de base personnelle, de titre de fenêtre ni d’historique de navigation.

## Licence

Tracker est publié sous [licence MIT](LICENSE).
