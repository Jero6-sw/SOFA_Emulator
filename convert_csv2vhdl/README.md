# convert_csv2vhdl : conversion de l'export CSV vers pkg_coeffs.vhd

Module VBA (Excel) qui convertit l'export CSV complet des HRIR produit par l'emulateur (`SOFA_Emulator.html`, v4.11, export "grille interpolee") en un package VHDL `pkg_coeffs.vhd` directement utilisable par le FPGA de spatialisation 3D, plus un extrait a recopier dans `pkg_son3d.vhd`.

Le principe de stockage exploite le miroir plan median `R(+theta) = L(-theta)` (voir `../mirroring_coefs.md`) : seule la moitie d'azimuts 0..180 deg est stockee, l'autre moitie est rendue par echange des index oreille gauche/droite (voir `../vhdl/pkg_sel_coeffs.vhd`).

## Hypotheses et conventions

- **Fichier d'entree** : export CSV "complet" de l'emulateur v4.11, avec :
  - 826 positions interpolees, pas 5 deg azimut / 10 deg elevation, densite azimutale comprimee en cos(elevation) vers les poles ;
  - convention SOFA : azimut antihoraire, 0 deg = avant, 90 deg = gauche ; elevation -90..+90 deg ;
  - 2 canaux x 128 echantillons a 32 kHz (reechantillonnage sinc depuis 44,1 kHz) ;
  - distance de rendu 25 % (modele de proximite parametrique, gain 1/r neutralise) ;
  - egalisation en champ diffus active (base HUTUBS pp1, 440 positions mesurees) ;
  - valeurs en float16 IEEE-754 big-endian hexadecimal (4 caracteres hexa par echantillon) ;
  - 8 lignes d'en-tete commencant par `#`, puis une ligne d'en-tete de colonnes, puis une ligne par position : `m,azimut_deg,elevation_deg,L0..L127,R0..R127`.
- **Convention azimut du FPGA** : 0 deg = avant, positif **horaire** (vers la droite). La conversion SOFA vers FPGA est faite automatiquement (`azimut_FPGA = 360 - azimut_SOFA`). Si votre moteur d'azimut est en realite antihoraire, retirer la conversion dans l'appel a `InterpHRIR` dans `GenererPkgCoeffs`.
- **Anneaux d'elevation** : par defaut 3 anneaux -40 deg / 0 deg / +60 deg (tags `M40`, `0`, `P60`, identiques aux noms du fichier pkg_coeffs existant). La liste est definie dans `GenererPkgCoeffs` (tableaux `tagAnneau` / `elevAnneau`).
- **Poles avant/arriere** : a 0 deg et 180 deg, un vecteur unique `C_LR_COEF_x` (moyenne des deux oreilles) sert aux deux oreilles, comme dans le fichier existant. Les mesures montrent que l'ecart entre oreilles y est faible (voir `../mirroring_coefs.md`, section axe median).
- **Quantification** : Q1.15, entier 16 bits signe = coefficient x 32768, saturation a +32767 / -32768, hexadecimal en complement a deux au format `X"...."`.
- **Interpolation** : les positions cibles (pas de 15 deg) ne tombent quasiment jamais sur la grille du CSV (comprimee en cos) ; le module interpole bilineairement : lineaire en azimut (avec enroulement 360 deg) dans chaque anneau d'elevation, puis lineaire en elevation entre les deux anneaux encadrants.
- **Les 128 coefficients sont toujours ecrits en totalite** : aucune troncature n'est appliquee.

## Entrees / sorties

| | |
|---|---|
| Entree | un fichier CSV d'export complet de l'emulateur (chemin demande a l'execution par `InputBox`, valeur par defaut `CHEMIN_CSV_DEFAUT`) |
| Sortie 1 | `pkg_coeffs.vhd` : package complet (type `tab_128_16_typ`, `C_AZIMUTH_NULL`, puis toutes les constantes `C_LR_COEF_*`, `C_LEFT_COEF_*`, `C_RIGHT_COEF_*`) |
| Sortie 2 | `maj_pkg_son3d.vhd` : extrait a recopier dans `pkg_son3d.vhd` (constants `C_NB_ELEVATION` et `C_NB_AZIMUTH_*`, anneaux `C_AZIMUTH_ELV_*`, table `C_ELEV_AZIMUTH`) |

## Parametres reglables (constantes en tete de module)

| Constante | Defaut | Role |
|---|---|---|
| `PAS_AZ_DEG` | 15 | pas azimutal des positions stockees (doit diviser 180) |
| `NB_VECT_MAX` | 72 | budget maximum de vecteurs de 128 coefficients |
| `PARTAGE_LR_POLES` | `True` | poles 0/180 : vecteur unique (moyenne L/R) ou deux vecteurs separes |

Avec les valeurs par defaut : 13 positions par anneau x 3 anneaux, soit 2 vecteurs `C_LR` + 11 positions x 2 oreilles par anneau = **24 vecteurs par anneau, 72 au total** (144 kbit / 18 Kio), couvrant 24 azimuts x 3 anneaux sur 360 deg grace au miroir. Si le pas change, regler `NB_VECT_MAX` en consequence (voir le tableau des tailles dans `../vhdl/README.md`) et utiliser la meme valeur de `PAS_AZ_DEG` que le package `../vhdl/pkg_sel_coeffs.vhd`.

## Description des fichiers et fonctions

`M_GenPkgCoeffs.bas` (a importer dans l'editeur VBA d'Excel, puis executer `GenererPkgCoeffs`) :

- `F16(s)` : decode un mot float16 IEEE-754 big-endian hexadecimal en `Double` (parse des 4 caracteres hexa, signe / exposant biaise 15 / mantisse, denormales incluses).
- `LireCSV(chemin)` : charge en memoire toutes les positions du CSV ; azimut normalise dans [0,360), lignes d'en-tete `#` ignorees.
- `InterpAnneau(elev, az, hL, hR)` : interpolation lineaire en azimut dans un anneau d'elevation donne, avec enroulement 360 deg (recherche des deux voisins encadrants, gestion des paires exactes et des anneaux a une position).
- `InterpHRIR(azSofa, elev, hL, hR)` : interpolation bilineaire de la HRIR a une position quelconque : azimut dans chaque anneau encadrant, puis melange elevationnel.
- `Q15(v)` : quantifie une valeur en Q1.15 et retourne l'hexadecimal 16 bits en complement a deux (avec saturation).
- `GenererPkgCoeffs()` : point d'entree ; lit le CSV, controle le budget de vecteurs, ecrit `pkg_coeffs.vhd` puis `maj_pkg_son3d.vhd`, et affiche un bilan (nombre de vecteurs, bits, positions couvertes).

## Tests de validation effectues

L'algorithme (decodage float16, interpolation bilineaire, quantification Q1.15, denombrement des vecteurs) a ete valide en transposant exactement les operations du module dans un banc JavaScript execute sur le CSV d'export reel :

- decodage integral des 826 positions sans valeur aberrante (NaN / infini), valeurs negatives bien restituees (bit de signe) ;
- interpolation aux positions sur grille exacte : poids nuls, valeurs restitues a l'identique de la lecture directe ;
- interpolation hors grille physiquement coherente (energies continues entre positions voisines, aux bornes des anneaux et aux poles) ;
- quantification Q1.15 verifiee en aller-retour sur l'ensemble des valeurs, saturation jamais atteinte sur ce jeu de donnees ;
- denombrement exact : 72 vecteurs de 128 coefficients avec la configuration par defaut, soit 147 456 bits ;
- noms, types et style des constantes generes conformes au `pkg_coeffs.vhd` existant (meme type `tab_128_16_typ`, memes tags d'anneaux `M40` / `0` / `P60`, meme style d'ecriture `X"...."`).

Le module VBA s'execute dans Excel ; il ne depend que de la bibliotheque VBA de base (pas de reference complementaire a activer). Chaque ligne porte un commentaire francais, conformement aux conventions du projet.
