<img src="design/logo.svg" alt="" width="96">

# Gribouy pour macOS

Dessinez par-dessus n'importe quelle app : pinceau, flèches, formes, texte, laser, tableau blanc et zoom.

App native écrite en Swift (AppKit et SwiftUI), sans Electron : moins de 10 Mo, rien ne tourne quand vous ne dessinez pas.

## Installer

Il faut macOS 14 ou plus récent, sur un Mac Apple silicon ou Intel.

1. Téléchargez Gribouy sur [kiru42.github.io/Gribouy](https://kiru42.github.io/Gribouy/).
2. Glissez Gribouy dans Applications.
3. Au premier lancement, macOS bloque l'app, car elle n'est pas encore notariée par Apple. Ouvrez Réglages Système > Confidentialité et sécurité, puis cliquez sur « Ouvrir quand même ».

## Utiliser

| Action | Touches |
| --- | --- |
| Dessiner ou reprendre le pointeur | ⇧⌘A, partout |
| Outils | B pinceau, P stylo, A flèche, R rectangle, D losange, O ovale, S tampon, N pastilles numérotées, T texte, H surligneur, L laser, E gomme |
| Choisir par numéro | 1 à 9 (rangée du haut, même en AZERTY) |
| Trait droit, forme régulière | ⇧ |
| Remplir une forme | Un clic sur la forme, puis le bouton de remplissage : contour, semi-transparent ou plein |
| Sélectionner plusieurs dessins | ⌘ glisser pour encadrer, ⇧ clic pour ajouter ou retirer, ⌘A pour tout prendre |
| Sélectionner un trait à main levée | ⌘ clic |
| Coller une image ou du texte d'une autre app | ⌘V. Une image se sélectionne par son bord ou avec ⌘ clic |
| Annuler, rétablir | ⌘Z, ⇧⌘Z |
| Barre d'outils, tableau blanc, tout effacer | ⌘T, ⌘E, ⌘K |
| Capture, zoom | ⌃⌥P, ⌃⌥M, partout |
| Pages du tableau blanc | ⇞ et ⇟ (fn ↑ et fn ↓), ou les flèches en haut du tableau |
| Projecteur autour du pointeur | ⌃⌥L, partout. Molette pour la taille, Échap pour quitter |
| Pendant la capture | Tracer une zone, cliquer pour tout l'écran, Échap pour annuler |
| Réglages | ⌘, |
| Quitter le dessin | Échap deux fois, ou clic droit |

La capture et le zoom demandent l'autorisation « Enregistrement de l'écran ».

L'app n'envoie aucune donnée. Elle ne contacte GitHub que pour chercher une nouvelle version, quand vous le demandez dans le menu ou si vous cochez la recherche quotidienne dans les réglages.

Le tableau blanc a ses propres dessins, séparés de ceux faits par-dessus les apps, et s'exporte en PDF depuis le menu.

Vos dessins sont gardés sur votre Mac, dans `~/Library/Application Support/Gribouy`, et reviennent à l'ouverture de l'app. Pour ne rien garder, cochez « Effacer les dessins en quittant » dans les réglages.

## Développer

Il faut Xcode 26 ou plus récent.

- `Sources/GribouyCore` : moteur de dessin, sans interface.
- `Sources/Gribouy` : fenêtres, clavier, réglages.

```bash
swift test
scripts/build-app.sh debug
build/Gribouy.app/Contents/MacOS/Gribouy --self-test
```

`scripts/build-app.sh` assemble l'app finale et `scripts/make-dmg.sh` son DMG. `--self-test` pilote la vraie app avec des événements clavier et souris. Lancez-le session ouverte et écran allumé, sinon certains contrôles sont ignorés.

L'app et le site existent en anglais, en français et en espagnol. Les textes de l'app sont dans les appels à `tr`, ceux du site dans `site/strings.mjs`. `node site/build.mjs` écrit le site dans `build/site`, et chaque push sur `main` le publie.

Le logo est dans `design`. Après une modification, lancez `scripts/make-icons.sh`.

## Publier une version

Poussez un tag : GitHub Actions lance les tests, construit le DMG et crée la release.

```bash
git tag v1.0.1
git push origin v1.0.1
```

## Licence

MIT, © 2026 Kiruban ([kiru42](https://github.com/kiru42)) : voir [LICENSE](LICENSE). Les autres licences sont dans [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
