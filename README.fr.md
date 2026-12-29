# KeyChang

Une app de barre des menus pour macOS, pour celles et ceux qui écrivent en **anglais, en français et en
russe**. Elle corrige les mots tapés avec la mauvaise disposition de clavier : tapez un mot puis une espace,
et il devient celui que vous vouliez écrire ; la disposition change toute seule.

| Vous tapez | Vous obtenez | |
|---|---|---|
| `руддщ` | `hello` | anglais |
| `ещгощгкы` | `toujours` | français |
| `ghbdtn` | `привет` | russe |

L’anglais et le français partagent la disposition ABC : un mot est donc converti entre cette disposition et
la disposition russe. Les trois langues sont actives dès le départ ; le menu « Langues » permet d’en
décocher.

**[Télécharger KeyChang.dmg](https://github.com/ARFARAR/KeyChang/releases/latest)** · bêta · macOS 14 ou
version ultérieure, Apple Silicon · [English](README.md) · [Русский](README.ru.md)

## Installation

1. Ouvrez le fichier `.dmg` et faites glisser KeyChang sur le dossier Applications, juste à côté.
2. Ouvrez KeyChang depuis Applications. La première fois, macOS refuse : l’app est signée par son auteur, et
   non par un développeur enregistré auprès d’Apple, et Apple ne l’a pas vérifiée. Fermez cette fenêtre.
3. Ouvrez Réglages Système → « Confidentialité et sécurité », faites défiler jusqu’à « Sécurité » et cliquez
   sur **« Ouvrir quand même »**. Le bouton reste visible environ une heure après l’étape 2.
4. Donnez la seule autorisation nécessaire, décrite ci-dessous.

La disposition ABC (pour l’anglais et le français) et une disposition russe doivent être activées dans
Réglages Système → Clavier → « Méthodes de saisie ».

### L’autorisation

KeyChang a besoin d’une seule autorisation, que macOS présente en termes alarmants. C’est justifié : une app qui
l’a peut voir ce que vous tapez et taper à votre place. KeyChang a besoin de la première chose pour repérer un
mot tapé avec la mauvaise disposition, et de la seconde pour le remplacer ; sans cette autorisation, l’app ne
voit aucune touche et ne corrige rien. Ce qui la rend digne de confiance est expliqué
[plus bas](#pourquoi-lapp-est-sûre-par-conception).

**macOS 27.3 ou version ultérieure.** L’élément de menu **« Donner l’accès… »** ouvre Réglages Système →
« Confidentialité et sécurité » → **« Ignorer les protections du système et des apps »**. Là :

1. Cliquez sur **+** et choisissez KeyChang : sous **« Demande récente »**, ou avec **« Choisir une app… »** dans
   Applications.
2. Choisissez **« Ignorer les protections système »**, et non **« Choisir des apps »**, qui limiterait KeyChang aux
   apps de votre liste.
3. Confirmez les cinq avertissements, cliquez sur **« Permettre d’ignorer les protections du système et des
   apps »** et saisissez votre mot de passe.

**macOS plus ancien.** Le même élément de menu ouvre la section **« Accessibilité »** (son nom est différent dans
macOS 27.0 à 27.2) : activez KeyChang dans la liste. Une autorisation donnée là reste valable après le passage à 27.3.

Elle ne demande jamais la « Surveillance de l’entrée », l’enregistrement de l’écran, l’accès complet au
disque, le micro, l’appareil photo ni vos contacts. Si quelque chose qui se présente comme KeyChang les
demande, ce n’est pas cette app.

**Quittez KeyChang depuis son menu avant de désactiver l’autorisation ou de retirer l’app de la liste.**
Retirer l’accès à une app en marche par laquelle passe le clavier peut bloquer la frappe.

## Utilisation

Écrivez, tout simplement. Un mot est vérifié quand vous le terminez par une espace ou une tabulation.

- **Une double pression sur la touche ⌥ droite** juste après une correction l’annule. À tout autre moment,
  elle convertit le dernier mot ; une nouvelle double pression rétablit ce même mot. Si l’app ne connaît
  pas de dernier mot, après un clic par exemple, elle convertit la sélection.
- **Elle apprend de vous.** Un mot dont vous laissez la correction annulée n’est plus jamais corrigé. Un mot
  converti trois fois à la main est ensuite converti tout seul.
- **« Langues »** dans le menu : cochez celles entre lesquelles corriger. Avec deux ou plus, toutes entre
  elles ; avec une seule ou aucune, l’app ne corrige rien d’elle-même. L’anglais, le français et le russe
  sont cochés dès le départ.
- **Le français** se tape avec la disposition ABC. Les accents ne sont jamais ajoutés : « акфтсфшы » devient
  `francais`. Un mot contenant une lettre tapée avec ⌥ (é, ç, œ) n’est jamais modifié.
- **« Langue du menu »** : anglais, français ou russe ; celle du système tant que vous n’avez pas choisi.
- **« Ouvrir le glossaire… »** : votre propre liste de mots à ne pas toucher, un par ligne.
- **« Lancer à l’ouverture de session »** est désactivé tant que vous ne le cochez pas.
- **« Nouvelle version 0.5 ! Mettre à jour ? »** apparaît en haut du menu quand il y en a une. Un clic la
  télécharge, la vérifie, remplace l’app et la relance ; l’autorisation reste valable. **« Rechercher les
  mises à jour chaque jour »** se décoche ; **« Rechercher les mises à jour maintenant »** interroge tout de
  suite, et la réponse est la première ligne quand vous rouvrez le menu.

L’app ne touche pas aux champs de mot de passe, ni à un mot terminé par Retour, ni, sauf si vous désactivez
ce réglage, aux listes et aux tableaux.

### Un dictionnaire ouvert, volontairement

Les mots que KeyChang apprend de vous ne sont pas cachés dans une base de données. Ce sont des lignes dans un
simple fichier texte que vous pouvez lire et modifier : **« Ouvrir le glossaire… »** dans le menu, ou
`~/Library/Application Support/KeyChang/glossary.txt`. C’est un choix délibéré : vous voyez tout ce que l’app
retient de vous, et vous pouvez le changer.

- **Trois conversions à la main font une règle.** Chaque fois que vous convertissez un mot par la double
  pression sur ⌥ et que vous le laissez ainsi, son compteur augmente de un. À **3**, l’app retient que cette
  combinaison de lettres doit **toujours** être convertie dans l’autre disposition, quoi que disent ses autres
  vérifications.
- Le compteur est noté sous la forme `mot tapé -> mot converti compteur` :

  ```
  ытса -> sncf 2
  ```

- Écrivez `3` vous-même, et la règle s’applique aussitôt. Supprimez la ligne, et elle est oubliée. L’app
  prend la modification en compte dès que vous enregistrez le fichier, sans redémarrage.
- L’orthographe compte exactement : `ытса` et `Ытса` sont deux entrées différentes.
- Une double pression sur ⌥ juste après une telle conversion l’annule et, si vous en restez là, oublie la règle.
- Un mot seul sur sa ligne, c’est l’inverse : il n’est jamais corrigé.

## Fonctionnement

```
touche → intercepteur → session → décision → remplacement → votre app
```

1. **L’intercepteur** reçoit chaque touche avant l’app au premier plan.
2. **La session** retient les touches du mot en cours, et jusqu’à 30 mots avant lui pour que la touche Retour
   arrière puisse y revenir. Un clic, une flèche, Retour ou un changement d’app les efface.
3. À l’espace ou à la tabulation, l’app **décide** : que donnent les mêmes touches dans chaque disposition ?
   Un mot connu dans sa propre langue reste tel quel. Sinon, elle consulte des listes de fréquence de
   50 000 mots par langue, le correcteur orthographique de macOS, votre glossaire et, pour les mots que
   personne ne connaît, un modèle de lettres tiré des mêmes listes. Dans le doute, le mot reste tel quel.
4. **Le remplacement** est tapé comme au clavier : des retours arrière, puis le mot. Les touches frappées
   pendant ces quelques millisecondes sont retenues, puis transmises dans l’ordre. Le presse-papiers n’est
   pas utilisé.

La session et la décision sont de la logique pure, sans appel à macOS. Les tests de l’auteur comprennent un
simulateur qui tape 120 000 événements aléatoires. Sur les listes qui ont servi au réglage, environ 98–99 %
des mots tapés avec la mauvaise disposition sont corrigés, et au plus 0,03 % des mots justes sont modifiés
par erreur ; les chiffres seront différents sur de vrais textes.

## Pourquoi l’app est sûre par conception

Une app qui voit le clavier doit mériter la confiance. Voici des propriétés du code, que vous pouvez vérifier :

- **Le réseau ne sert qu’aux mises à jour.** Au lancement puis une fois par jour, l’app demande à GitHub
  quelle est la dernière version ; décochez **« Rechercher les mises à jour chaque jour »** et elle ne le fait plus
  qu’à votre demande. La requête ne dit rien de vous ni de ce que vous tapez ; GitHub voit votre adresse IP,
  comme tout site. Le code
  réseau tient dans un seul module, `Sources/KeyChangUpdate`, qui n’a pas accès à ceux qui voient les touches.
  Ni statistiques, ni rapports de plantage.
- **Une mise à jour doit porter la signature de l’auteur.** L’app n’installe qu’une version plus récente,
  signée avec le même certificat qu’elle. Quelqu’un qui aurait piraté le compte GitHub ne pourrait pas vous
  envoyer sa propre app par ce moyen.
- **Pas de code tiers.** Le projet n’a aucune dépendance : seulement Swift et macOS.
- **Ce que vous tapez n’est pas conservé.** Les mots avant le curseur ne vivent qu’en mémoire et sont oubliés
  au clic, à Retour ou au changement d’app. Sur le disque se trouvent les réglages et votre glossaire, un
  simple fichier texte dans `~/Library/Application Support/KeyChang` : les mots dont vous avez annulé la
  correction et ceux que vous avez convertis à la main, avec un compteur.
- **Le journal ne contient aucun texte** : seulement des compteurs, des durées, des noms de disposition et des
  motifs comme `known-elsewhere`.
- **Les mots de passe sont protégés deux fois.** Dans les champs de mot de passe, macOS active la saisie
  sécurisée et ne donne aucune touche à l’app. En plus, KeyChang demande quel type de champ est actif avant la
  première lettre d’un mot et avant d’écrire quoi que ce soit ; dans un champ de mot de passe, elle ne retient
  rien et n’écrit rien.
- **Aucune touche n’est perdue.** Les touches retenues sont libérées à la fin du remplacement, ou par une
  minuterie s’il ne répond pas. Si macOS retire l’autorisation, l’app arrête d’elle-même son intercepteur.
- **Hardened Runtime, sans droits particuliers.** Les autres programmes ne peuvent ni y injecter une
  bibliothèque, ni y attacher un débogueur.

Ce qu’elle ne promet pas :

- Les apps qui n’indiquent pas quel type de champ est actif, dont certaines apps Electron, ne sont couvertes
  que par la première des deux protections des mots de passe.
- Les mots absents des listes sont transmis au correcteur orthographique de macOS, un service système d’Apple.
- **« Convertir la sélection via le presse-papiers »** est désactivé. Si vous l’activez, le texte sélectionné
  passe par le presse-papiers et peut rester dans l’historique d’un gestionnaire de presse-papiers.
- Au démarrage, l’app lance une fois votre shell de connexion pour lire `PATH`, afin de ne pas toucher aux noms
  des commandes installées.
- Elle ne tourne pas dans un bac à sable et n’est pas notariée par Apple. Si vous préférez ne pas vous fier à
  la version prête à l’emploi, comparez son SHA-256 à celui de la page de publication, ou compilez-la vous-même.

## Compilation

macOS 14 ou version ultérieure et les Command Line Tools avec Swift 6 ; Xcode n’est pas nécessaire.

```sh
make signing-cert   # une fois : une signature locale, pour que macOS conserve l’autorisation
make run            # compiler, signer et lancer l’app
make dist           # le .dmg ; le Finder dispose sa fenêtre, macOS peut demander l’accord pour le contrôler
```

`Sources/KeyChangCore` contient la logique pure, `Sources/KeyChangMac` tout ce qui touche à macOS et
`Sources/KeyChang` l’app elle-même. Les repères comme D3, F15, I5, K4 ou P8 dans les commentaires renvoient aux
documents de travail de l’auteur, qui ne sont pas publiés ; les tests non plus.

## Licence

Copyright 2026 Aleksei Riapolov. [Apache License 2.0](LICENSE) : vous pouvez utiliser, modifier et
redistribuer KeyChang et vos forks. Conservez les mentions de droits d’auteur et le fichier
[NOTICE](NOTICE), qui nomme l’auteur d’origine, et signalez les fichiers que vous avez modifiés.

Les listes de mots de `Data/frequency` appartiennent à un tiers, sous licence
[CC-BY-SA-4.0](Data/frequency/LICENSE.md).
