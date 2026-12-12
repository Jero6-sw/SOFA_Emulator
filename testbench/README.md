# Testbench — SOFA_Emulator v4.5

Banc d'essai de [SOFA_Emulator.html](../SOFA_Emulator.html), organisé en **deux générations de campagnes** :

- **Génération 1 (V2.0, 29/10/2026)** — tests des fondations : lecteur NetCDF-3, extraction SOFA, codage float16/float32, rééchantillonnage, métriques ITD/ILD, sur une copie figée des algorithmes (`app_fonctions.js`) et un fichier SOFA synthétique embarqué ;
- **Génération 2 (V4.4/V4.5, 12/12/2026)** — campagnes de la chaîne des 7 étapes, de l'égalisation en champ diffus, du lissage temporel des coefficients et de la structure du fichier, **extraites à la volée du script publié** : elles testent toujours l'état réel du dépôt, aucune copie manuelle à maintenir.

Au total : **151 vérifications, 0 échec** (102 génération 1 + 49 génération 2).

## Contenu

| Fichier | Génération | Rôle |
|---|---|---|
| `extraire_script.js` | 2 | Bibliothèque d'extraction : lit le script de `../SOFA_Emulator.html`, en découpe les fonctions et compile des machines virtuelles avec stubs d'interface (`$`, `sofa`, minuteries capturées) |
| `test_chaine_coefficients.js` | 2 | Non-régression de la chaîne des 7 étapes : énergies aux distances de référence, gain 1/r neutralisé, troncature, longueurs 767/557, point neutre V4.2, égalisation neutre, float16 (12 vérifications) |
| `test_eq_champ_diffus.js` | 2 | Égalisation en champ diffus (V4.4) : invariant eq·D = 1 bin à bin, mapping `earSwap`, garde-fou des bins vides, shelf de test (énergie, ITD, grave) (10 vérifications) |
| `test_lissage_coefficients.js` | 2 | Lissage temporel des coefficients (V4.5) : modes direct/fondu, rampe demi-cosinus de 8 paliers de 12 ms, padding, état final exact, interruption, génération, rotation rapide (19 vérifications) |
| `test_structure.js` | 2 | Structure du fichier publié : syntaxe, 7 étapes, identifiants sans doublon, cases attendues, ordre rotation → lissage, commentaire par ligne, VERSION (8 vérifications) |
| `app_fonctions.js` | 1 | Bibliothèque figée des algorithmes V2.0 (parseur NetCDF-3, extraction SOFA, HRIR, rééchantillonnage sinc/linéaire, codage float16/32), sans dépendance au DOM |
| `gen_sofa_synthetique.js` | 1 | Générateur d'un fichier SOFA synthétique (NetCDF-3 classic v1 + 64-bit offset v2) : 3 positions, impulsions de Dirac à ITD (±83,33 µs) et ILD (±6,02 dB) théoriques connus |
| `test_netcdf.js` | 1 | Non-régression : lecture exacte des deux formats NetCDF-3 (32 vérifications) |
| `test_float16.js` | 1 | Conversion IEEE-754 demi-précision, encodage hexadécimal CSV, effet de la quantification (37 vérifications) |
| `test_reechantillonnage.js` | 1 | Fidélité en bande, rejet d'aliasing, préservation ITD/ILD — sinc vs linéaire (14 vérifications) |
| `test_itd_ild.js` | 1 | Validité ITD/ILD sur la chaîne complète : positions exactes, interpolation, miroir, float16, rééchantillonnage (19 vérifications) |
| `results/resultats_*.json` | 1 + 2 | Rapports détaillés de la dernière exécution de chaque campagne |
| `ANALYSE.md` | 1 | Analyse et interprétation des résultats V2.0 |
| `ANALYSE_V45.md` | 2 | Analyse et interprétation des résultats V4.4/V4.5 (valeurs mesurées, théorie, verdicts) |

## Exécution (Node.js ≥ 14, aucune dépendance)

```bash
cd testbench
# Génération 2 — extrait le script de ../SOFA_Emulator.html (le fichier publié) :
node test_chaine_coefficients.js   # → results/resultats_chaine_coefficients.json
node test_eq_champ_diffus.js       # → results/resultats_eq_champ_diffus.json
node test_lissage_coefficients.js   # → results/resultats_lissage_coefficients.json
node test_structure.js              # → results/resultats_structure.json
# Génération 1 — autonome (bibliothèque figée + SOFA synthétique embarqué) :
node test_netcdf.js                 # → results/resultats_netcdf.json
node test_float16.js                # → results/resultats_float16.json
node test_reechantillonnage.js      # → results/resultats_reechantillonnage.json
node test_itd_ild.js                # → results/resultats_itd_ild.json
```

Chaque script affiche `N réussites / M échecs` et écrit son rapport JSON dans `results/` (écrasé à chaque exécution).

## Comment fonctionnent les campagnes de génération 2

`extraire_script.js` lit le **script complet** du `SOFA_Emulator.html` publié à la racine du dépôt, en découpe les fonctions nommées (accolades appariées) et les compile dans une **portée fermée** dont les paramètres remplacent les globaux de l'application :

| Remplacement | Rôle |
|---|---|
| `$` (stub) | éléments du DOM : `value` des curseurs, `checked` des cases (distance, troncature, précision, gain 1/r, spatialisation, égalisation, lissage) |
| `sofa` (objet factice) | fichier SOFA synthétique : N, M, R, `hrir` plat, `earSwap`, champs `eqL`/`eqR`/`eqM` |
| constantes numériques | `TETE_A` = 0,0875, `R0` = 1,7, `K_OMBRE` = 1,5, `FREQ_PROX` = 350 Hz, `L_PROX` = 512, `FEN_TRONC` = 16, `MET_Q`/`MET_SEC` = 2 |
| `ctx` (factice) | contexte audio : `createBuffer` instrumenté ; toute autre utilisation lève une erreur (la chaîne ne doit jamais y toucher) |
| `setTimeout` (capturé) | minuteries du module de lissage empilées dans une file : le test déclenche les paliers **manuellement**, sans attente réelle |

Le module de lissage (V4.5) est extrait en bloc, de sa bannière jusqu'à `applyHRIR`, et exécuté **tel que publié** — seule la couche temporelle est remplacée. Les campagnes sont ainsi **déterministes** (aucun aléatoire, aucune horloge, aucun réseau) et rejouent les références théoriques documentées (`ANALYSE_V45.md`) :

- énergie du noyau $= 2 \cdot (R_0/r)^2$ (plafonnée à 2·10^(15/10) ≈ 63,25 à 1 % par la borne ±15 dB du modèle de proximité) ;
- longueurs 767 (= N + L_PROX − 1) et 557 (= 767 × 32/44,1 arrondi) ;
- invariant de l'égalisation $eq(k) \cdot D(k) = 1$ bin à bin, par oreille, avec et sans `earSwap` ;
- rampe du lissage $\alpha_k = \tfrac{1}{2}(1 - \cos \pi k/8)$ sur 8 paliers de 12 ms, état final exact.

## Comment lire les résultats

### Format d'un rapport JSON (`results/resultats_*.json`)

```json
{
  "test": "Nom de la campagne",
  "passes": 32,
  "echecs": 0,
  "mesures": { },
  "cas": [
    {
      "nom": "classic v1 · fréquence d'échantillonnage",
      "attendu": 48000,
      "obtenu": 48000,
      "ok": true
    }
  ]
}
```

- `passes` / `echecs` : nombre de vérifications réussies / échouées (un banc sain affiche `echecs: 0`).
- `cas` : détail de chaque vérification — `nom` (ce qui est testé), `attendu` (valeur théorique), `obtenu` (valeur mesurée par le banc), `ok` (verdict).
- `mesures` (selon les campagnes) : mesures numériques brutes sans verdict (nombre de bins contrôlés, nombre de lignes de script…).

### Méthode de lecture

1. **En-tête du rapport** : commencer par `passes` / `echecs`. Un banc sain affiche `echecs: 0`.
2. **En cas d'échec** : chercher dans `cas` les entrées `"ok": false` ; le champ `nom` dit ce qui est testé, `attendu` donne la théorie, `obtenu` la mesure.
3. **Tolérances** : chaque vérification admet soit une **égalité stricte** (bits, chaînes : `attendu === obtenu`), soit une **tolérance absolue** (ex. ITD ±0,05 ms, float32 ±10⁻⁵) — la marge et sa justification sont indiquées dans le nom du cas et dans `ANALYSE_V45.md`.
4. **Interprétation transversale** : croiser les rapports avec `ANALYSE.md` (génération 1) et `ANALYSE_V45.md` (génération 2), qui contiennent les tableaux de synthèse, les valeurs mesurées et l'explication de chaque chiffre.

### Unités et conventions

| Grandeur | Unité | Convention |
|---|---|---|
| ITD | ms | corrélation croisée en bande étroite à f₀ (positive = oreille droite en retard) |
| ILD | dB | 10·log₁₀(énergie gauche / énergie droite) (positif = gauche plus fort) |
| Énergie du noyau | sans unité | somme des carrés des deux canaux (cible 2 depuis la V4.3) |
| Codage | hexadécimal | bits IEEE-754 gros-boutistes : 8 chiffres (float32, ex. `3f800000`), 4 chiffres (float16, ex. `3c00`) |
| Azimuts | degrés | UI horaire : +90° = droite, 0° = avant, −90° = gauche (fichiers SOFA antihoraires : azimut négativé) |
| Minuteries | ms | paliers du lissage déclenchés manuellement par le banc (aucune attente réelle) |

### Reproductibilité

Les deux générations sont **déterministes** : aucun aléatoire, aucune horloge, aucun accès réseau. Deux exécutions successives produisent des JSON identiques — les rapports archivés dans `results/` correspondent donc exactement aux scripts de cette version (V4.5, 12/12/2026).
