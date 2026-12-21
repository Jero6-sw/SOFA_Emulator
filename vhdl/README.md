# vhdl : selection synthesable du jeu de coefficients de pkg_coeffs.vhd

Package VHDL generique qui convertit un azimut et une elevation en la selection du jeu de coefficients stocke dans `pkg_coeffs.vhd` le plus adapte, en exploitant le miroir plan median `R(+theta) = L(-theta)` (voir `../mirroring_coefs.md`).

## Hypotheses et conventions

- **Entrees de `f_sel_coeffs`** :
  - azimut : `std_logic_vector(8 downto 0)`, 0..360 deg, 0 deg = avant, positif **horaire** (vers la droite), meme convention que les constantes de `pkg_coeffs.vhd` ;
  - elevation : `std_logic_vector(7 downto 0)`, 0..180 deg, codage = plage physique -90..+90 deg decalee de +90 deg (0 deg = pole bas, 90 deg = plan horizontal, 180 deg = pole haut). Si votre codeur d'angle utilise un autre codage, seules les valeurs des generics `ELEV_ANNEAU_x` changent.
- **Sortie** : enregistrement `r_sel_typ` compose de `elev` (index d'anneau, rang de `C_ELEV_AZIMUTH`) et de `az_l` / `az_r` (index dans l'anneau pour les oreilles gauche et droite). Largeurs calculees automatiquement (`C_W_EL`, `C_W_AZ`) ; completer par des zeros a gauche pour remplir `r_channel_typ` de `pkg_son3d` (index sur 7 bits).
- **Aucun integer dans le chemin synthetise** : uniquement des `std_logic_vector` avec des comparateurs et des soustracteurs, litteraux decimaux via `conv_std_logic_vector`. Les integers restent confines au precalcul (generics, indices de boucles deployees, `f_clog2`), qui ne genere aucun materiel.
- **Anneaux** : 3 par defaut a -40 deg / 0 deg / +60 deg (elevations codees 50 / 90 / 150), dans le meme ordre que `C_ELEV_AZIMUTH` de `pkg_son3d`.
- **Miroir** : la moitie d'azimuts 0..180 deg est stockee ; pour un azimut de 181..360 deg, l'index oreille gauche est l'image miroir de la position repliee et l'index oreille droite en est le complementaire (`az_r = NB_AZ - az_l`), ce qui realise le miroir sans aucune logique de cote.
- **Arrondis deterministes** : a mi-chemin entre deux positions, l'azimut penche vers 180 deg ; a mi-chemin entre deux anneaux, l'anneau d'index le plus bas gagne.
- **Contrainte** : `PAS_AZ_DEG` doit diviser 180 (valeurs valides : 5, 6, 9, 10, 12, 15, 18, 20, 30, 36, 45, 60, 90, 180).
- **VHDL-2008 requis** (package generique ; natif dans Vivado). Repli VHDL-93 : supprimer la clause `generic` et l'instanciation finale, declarer les cinq parametres en constantes en tete de package ; tout le reste du code est inchange.

## Entrees / sorties

| | |
|---|---|
| Entree | `azimut` (0..360 deg, 9 bits) et `elevation` (0..180 deg, 8 bits) |
| Sortie | `r_sel_typ` : `elev`, `az_l`, `az_r` |
| Utilisation | canal gauche : anneau `elev`, entree `az_l` ; canal droit : entree `az_r`. Avec `t_elevation_typ` / `t_azimuth` de `pkg_son3d`, le canal gauche lit `C_ELEV_AZIMUTH(elev)(az_l)` et le canal droit `C_ELEV_AZIMUTH(elev)(az_r)`. |

Correspondance avec l'anneau genere par `../convert_csv2vhdl/M_GenPkgCoeffs.bas` (pas de 15 deg) : index 0 = `C_LR_COEF_0`, index 1..11 = `C_LEFT_COEF_15..165`, index 12 = `C_LR_COEF_180`, index 13..23 = `C_RIGHT_COEF_165..15`. Cas general : index 0 = `C_LR_COEF_0`, index 1..(180/pas - 1) = `C_LEFT_COEF_pas..(180-pas)`, index 180/pas = `C_LR_COEF_180`, puis les `C_RIGHT` decroissants jusqu'a `C_RIGHT_COEF_pas`.

## Description du fichier et des fonctions

`pkg_sel_coeffs.vhd` :

- generics : `PAS_AZ_DEG` (pas azimutal), `NB_ANNEAUX` (1 a 3 anneaux), `ELEV_ANNEAU_0/1/2` (elevations codees des anneaux, 90 = plan horizontal) ;
- `f_clog2(v)` : precalcul d'elaboration de la largeur suffisante pour un index ;
- constantes derivees : `C_NB_POS_DEMI` (positions stockees 0..180), `C_NB_AZ_ANNEAU` (entrees par anneau), `C_W_POS`, `C_W_AZ`, `C_W_EL` (largeurs d'index), `C_ELEV_ANNEAUX` (table des elevations) ;
- `f_sel_coeffs(azimut, elevation)` en cinq etapes :
  1. selection de l'anneau d'elevation le plus proche (comparateurs deployes, distance en valeur absolue sur 8 bits) ;
  2. pliage de l'azimut dans la moitie stockee 0..180 deg (soustracteur 360 - azimut) ;
  3. arrondi au multiple du pas le plus proche (seuils `pas x i - pas/2` deployes) ;
  4. index oreille gauche (extension directe, ou image miroir `NB_AZ - k` si moitie haute) ;
  5. index oreille droite (complementaire `NB_AZ - az_l`, le point avant reste partage) ;
- `package pkg_sel_coeffs is new work.pkg_sel_coeffs_gen generic map (...)` : instanciation par defaut, seul endroit ou la taille de la table se regle.

## Taille de la table selon le pas (3 anneaux, 128 coefficients, 16 bits)

| PAS_AZ_DEG | positions/anneau | vecteurs/anneau | total (3 anneaux) | taille |
|---|---|---|---|---|
| 10 deg | 19 | 36 | 108 | 216 kbit / 27 Kio |
| 12 deg | 16 | 30 | 90 | 180 kbit / 22,5 Kio |
| **15 deg (defaut)** | **13** | **24** | **72** | **144 kbit / 18 Kio** |
| 18 deg | 11 | 20 | 60 | 120 kbit / 15 Kio |
| 20 deg | 10 | 18 | 54 | 108 kbit / 13,5 Kio |
| 30 deg | 7 | 12 | 36 | 72 kbit / 9 Kio |
| 45 deg | 5 | 8 | 24 | 48 kbit / 6 Kio |
| 60 deg | 4 | 6 | 18 | 36 kbit / 4,5 Kio |

Regler la meme valeur de `PAS_AZ_DEG` dans `../convert_csv2vhdl/M_GenPkgCoeffs.bas` pour que les constantes generees et la selection restent coherentes.

## Tests de validation effectues

L'algorithme a ete verifie en transposant exactement les operations `std_logic_vector` du VHDL (memes largeurs, memes comparateurs, memes soustracteurs, memes debordements tronques) dans un banc execute contre une reference independante (plus proche voisin calcule en double precision sur tout l'anneau et toutes les elevations) :

- **1 306 820 cas** : 20 valeurs de `PAS_AZ_DEG` (de 4 a 180 deg) x 361 azimuts (0..360 deg) x 181 elevations (0..180 deg), plus les configurations a 1 et 2 anneaux ;
- **0 ecart** sur l'ensemble ; les cas d'egalite parfaite (azimut exactement a mi-chemin de deux positions, elevation exactement entre deux anneaux) suivent la regle documentee : vers 180 deg pour l'azimut, vers l'anneau d'index le plus bas pour l'elevation ;
- largeurs d'index verifiees sans debordement pour toutes les configurations testees ;
- cas de controle (pas de 15 deg, 3 anneaux -40/0/+60) : (0 deg, 90 deg) donne `az_l = az_r = 0` ; (90 deg, 90 deg) donne 6 / 18 ; (270 deg, 90 deg) donne 18 / 6 (miroir) ; (180 deg, 90 deg) donne 12 / 12 ; (45 deg, 20 deg) donne 3 / 21 sur l'anneau bas ; (355 deg, 130 deg) donne 0 / 0 (arrondi vers l'avant).

Ces resultats ont ete obtenus par transposition logique (aucun simulateur VHDL dans l'environnement de developpement) ; une verification par simulation VHDL reste recommandee avant synthese, les cas de controle ci-dessus fournissant un jeu de vecteurs de test pret a l'emploi.
