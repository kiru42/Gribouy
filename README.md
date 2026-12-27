# DrawPen pour macOS

Dessinez par-dessus n'importe quelle app : pinceau, flèches, formes, texte, laser, tableau blanc et zoom.

App native écrite en Swift (AppKit et SwiftUI), sans Electron : moins de 10 Mo, rien ne tourne quand vous ne dessinez pas.

## Installer

Il faut macOS 14 ou plus récent, sur un Mac Apple silicon ou Intel.

1. Téléchargez DrawPen sur [kiru42.github.io/DrawPen](https://kiru42.github.io/DrawPen/).
2. Glissez DrawPen dans Applications.
3. Au premier lancement, macOS bloque l'app, car elle n'est pas encore notariée par Apple. Ouvrez Réglages Système > Confidentialité et sécurité, puis cliquez sur « Ouvrir quand même ».

## Utiliser

| Action | Touches |
| --- | --- |
| Dessiner ou reprendre le pointeur | ⇧⌘A, partout |
| Outils | B pinceau, P stylo, A flèche, R rectangle, D losange, O ovale, S tampon, T texte, H surligneur, L laser, E gomme |
| Choisir par numéro | 1 à 9 (rangée du haut, même en AZERTY) |
| Trait droit, forme régulière | ⇧ |
| Annuler, rétablir | ⌘Z, ⇧⌘Z |
| Barre d'outils, tableau blanc, tout effacer | ⌘T, ⌘E, ⌘K |
| Capture, zoom | ⇧⌘P, ⇧⌘M |
| Réglages | ⌘, |
| Quitter le dessin | Échap deux fois, ou clic droit |

La capture et le zoom demandent l'autorisation « Enregistrement de l'écran ». L'app n'envoie aucune donnée.

## Développer

Il faut Xcode 26 ou plus récent.

- `Sources/DrawPenCore` : moteur de dessin, sans interface.
- `Sources/DrawPen` : fenêtres, clavier, réglages.

```bash
swift test
scripts/build-app.sh debug
build/DrawPen.app/Contents/MacOS/DrawPen --self-test
```

`scripts/build-app.sh` assemble l'app finale et `scripts/make-dmg.sh` son DMG. `--self-test` pilote la vraie app avec des événements clavier et souris. Lancez-le session ouverte et écran allumé, sinon certains contrôles sont ignorés.

Le site est dans `site` et se publie à chaque push sur `main`.

## Publier une version

Poussez un tag : GitHub Actions lance les tests, construit le DMG et crée la release.

```bash
git tag v1.0.1
git push origin v1.0.1
```

## Licence

MIT, © 2026 Kiruban ([kiru42](https://github.com/kiru42)) : voir [LICENSE](LICENSE). Les autres licences sont dans [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
