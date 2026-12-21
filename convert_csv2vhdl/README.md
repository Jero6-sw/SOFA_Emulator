# convert_csv2vhdl : conversion de l'export CSV vers pkg_coeffs.vhd

Module VBA (Excel) qui convertit l'export CSV complet des HRIR produit par l'emulateur (`SOFA_Emulator.html`, export "grille interpolee" ou "complet") en un package VHDL `pkg_coeffs.vhd` directement utilisable par le FPGA de spatialisation 3D, plus un extrait a recopier dans `pkg_son3d.vhd`.

Le principe de stockage exploite le miroir plan median `R(+theta) = L(-theta)` (voir `../mirroring_coefs.md`) : seule la moitie d'azimuts 0..180 deg est stockee, l'autre moitie est rendue par echange des index oreille gauche/droite (voir `../vhdl/pkg_sel_coeffs.vhd`).

## Hypotheses et conventions

- **Fichier d'entree** : export CSV de l'emulateur (v4.12 et ulterieurs : entier 16 bits signe Q1.15 ; versions anterieures : float16 ou float32 IEEE-754 big-endian hexadecimal), avec :
  - convention SOFA : azimut antihoraire, 0 deg = avant, 90 deg = gauche ; elevation -90..+90 deg ;
  - 2 canaux x N echantillons (128 par defaut) a 32 kHz (reechantillonnage sinc depuis 44,1 kHz) ;
  - distance de rendu 25 % (modele de proximite parametrique, gain 1/r neutralise) ; distance toujours exprimee en pourcentage de la distance de mesure, jamais en metres ;
  - lignes d'en-tete commencant par `#`, une ligne d'en-tete de colonnes, puis une ligne par position : `m,azimut_deg,elevation_deg,L0..L(N-1),R0..R(N-1)`.
- **Rien n'est presuppose sur la grille** : le module deduit du CSV le nombre de positions, le nombre de coefficients par canal, la liste des anneaux d'elevation et la liste d'azimuts de chaque anneau (grille mesuree ou interpolee, azimuts comprimes en cos(elevation) ou non, azimuts non entiers acceptes).
- **Format auto-detecte** : la ligne de metadonnees `# valeurs:` indique l'encodage (entier 16 bits signe Q1.15 depuis la v4.12, float16 ou float32 avant). Sans metadonnee, une heuristique tranche sur la premiere ligne de donnees (majorite d'entiers 16 bits bornes, de mots hexa de 4 chiffres ou de 8 chiffres).
- **Convention azimut du FPGA** : 0 deg = avant, positif **horaire** (vers la droite). La conversion SOFA vers FPGA est faite automatiquement (`azimut_FPGA = 360 - azimut_SOFA`, normalise dans [0,360[). Si votre moteur d'azimut est en realite antihoraire, retirer la conversion dans `LitCSV`.
- **Anneaux d'elevation** : tous les anneaux presents dans le CSV sont proposes par defaut ; une boite de dialogue permet de n'en garder que quelques-uns (ex. `-40,0,60`). Les elevations sont regroupees avec une tolerance de 0,25 deg (`TOL_ELEV`).
- **Azimuts stockes** : par anneau, les azimuts reels du CSV sont conserves (pas uniforme ou non) ; ceux au-dela de 180 deg sont ramenes par miroir `360 - a`, les poles 0 et 180 deg sont accroches exactement, les doublons a 0,005 deg pres fusionnes.
- **Poles avant/arriere et anneaux polaires** : a 0 deg et 180 deg, un vecteur unique `C_LR_COEF_x` (moyenne des deux oreilles) sert aux deux oreilles, comme dans le fichier existant (ecart entre oreilles faible sur l'axe median, voir `../mirroring_coefs.md`). Un anneau reduit a un seul point (|elevation| ~ 90 deg) donne un vecteur unique `C_LR_COEF_90_ELV_x` d'azimut conventionnel 90 deg.
- **Quantification** : Q1.15, entier 16 bits signe = coefficient x 32768 (arrondi arithmetique), saturation a +32767 / -32768, hexadecimal en complement a deux au format `X\"....\"`. Le bilan final signale le nombre de valeurs saturees.
- **Interpolation** : les positions cibles sont celles du CSV (aucune re-grille) ; l'interpolation bilineaire ne sert que si une position demandee tombe entre des positions du CSV : lineaire en azimut (enroulement 360 deg) dans chaque anneau d'elevation, puis lineaire en elevation entre les deux anneaux encadrants.

## Entrees / sorties

| | |
|---|---|
| Entree | un fichier CSV d'export de l'emulateur (chemin demande a l'execution par `InputBox`, valeur par defaut `CHEMIN_CSV_DEFAUT`) |
| Sortie 1 | `pkg_coeffs.vhd` : package complet (`C_NB_COEF`, type `tab_N_16_typ`, `C_AZIMUTH_NULL`, puis par anneau les constantes `C_LR_COEF_*`, `C_LEFT_COEF_*`, `C_RIGHT_COEF_*` avec suffixe `ELV_<tag>`) |
| Sortie 2 | `maj_pkg_son3d.vhd` : extrait a recopier dans `pkg_son3d.vhd` (`C_NB_ELEVATION`, `C_NB_AZIMUTH_<tag>`, agregats `C_AZIMUTH_ELV_<tag>`, table `C_ELEV_AZIMUTH`) |

Nommage genere (suffixe `ELV_` comme dans le `pkg_coeffs.vhd` du projet) :

- tag d'anneau : `M40` = -40 deg, `0` = 0 deg, `P60` = +60 deg, `P12_50` = +12,50 deg ;
- vecteurs : `C_LR_COEF_0_ELV_0`, `C_LEFT_COEF_45_ELV_0`, `C_LR_COEF_180_ELV_0`, `C_RIGHT_COEF_45_ELV_0`, `C_LR_COEF_90_ELV_M90` ;
- l'ordre d'un agregat `C_AZIMUTH_ELV_<tag>` est : `C_LR_COEF_0`, puis les `C_LEFT` par azimut croissant, puis `C_LR_COEF_180`, puis les `C_RIGHT` par azimut decroissant (miroir), le vecteur unique d'un anneau a un point venant en fin ;
- les anneaux de tailles differentes sont bourres de `C_AZIMUTH_NULL` : tous les `C_NB_AZIMUTH_<tag>` valent la taille du plus grand anneau (a utiliser pour dimensionner `t_azimuth` dans `pkg_son3d.vhd`).

## Parametres reglables (constantes en tete de module)

| Constante | Defaut | Role |
|---|---|---|
| `CHEMIN_CSV_DEFAUT`, `CHEMIN_VHD_DEFAUT`, `CHEMIN_SON3D_DEFAUT` | `C:\SOFA\...` | chemins proposes dans les boites de dialogue |
| `NB_VECT_MAX` | 2048 | budget maximum de vecteurs generes (garde-fou memoire) |
| `TOL_ELEV` | 0,25 deg | tolerance de regroupement des elevations en anneaux |

Avec l'export interpole complet (826 positions, 19 anneaux de -90 a +90 deg), tous les anneaux generent 826 vecteurs ; une selection `-40,0,60` en genere 163. Le bilan final affiche le nombre de vecteurs, la memoire en bits / Kio / blocs BRAM36 et le nombre de bourrages.

## Description des fichiers et fonctions

`M_GenPkgCoeffs.bas` (a importer dans l'editeur VBA d'Excel, puis executer `GenererPkgCoeffs`) :

- `EstHexa(s)`, `EstEntier(s)`, `EstDecimal(s)` : tests de format stricts (independants de la locale Windows ; le point decimal est impose, la virgule est le separateur de champs).
- `F16(s)` : decode un mot float16 IEEE-754 big-endian hexadecimal en `Double` (signe, exposant biaise 15, mantisse, denormales incluses).
- `F32hex(s)` : decode un mot float32 IEEE-754 big-endian hexadecimal (8 caracteres).
- `DecodeCoef(s, ok)` : aiguille selon le format detecte ; pour l'entier 16 bits, valeur = entier / 32768.
- `LitLignes(chemin, lignes)` : lecture binaire integrale, suppression d'un eventuel BOM UTF-8, decoupage en lignes tolerant (CRLF, LF ou CR).
- `LitCSV(chemin)` : detection du format (metadonnees `# valeurs:`, sinon heuristique), deduction du nombre de coefficients, decodage de toutes les positions avec diagnostic des lignes sautees (nombre de colonnes, angles ou coefficients illisibles) et des doublons ignores ; conversion d'azimut SOFA vers FPGA.
- `DetecteAnneaux(elAnneaux, nbParAnneau)` : regroupe les elevations presentes en anneaux triees (tolerance `TOL_ELEV`) et compte leurs positions.
- `ListeAzAnneau(el, azs, nAz)` : liste triee des azimuts du demi-plan 0..180 deg de l'anneau (miroir, accrochage des poles, dedoublonnage).
- `RemplitAnneau(el, polaire, azs, noms, nAz)` : prepare un anneau : detection du pole, liste d'azimuts, noms VHDL uniques (arrondi a l'unite, repli sur 1 puis 2 decimales en cas de collision).
- `InterpAnneau(elev, az, hL, hR)` : interpolation lineaire en azimut dans un anneau d'elevation donne, avec enroulement 360 deg (recherche des deux voisins encadrants, gestion des positions exactes et des anneaux a une position).
- `InterpHRIR(az, elev, hL, hR)` : interpolation bilineaire : azimut dans chaque anneau encadrant, puis melange elevationnel (clamp aux bornes de la grille).
- `Q15(v)` : quantifie en Q1.15 et retourne l'hexadecimal 16 bits en complement a deux (arrondi arithmetique, saturation).
- `TagAnneau(el)` : nom d'anneau VHDL (`-40` -> `M40`, `0` -> `0`, `+12,50` -> `P12_50`).
- `GenererPkgCoeffs()` : point d'entree ; lit le CSV, analyse la grille, propose la selection d'anneaux, controle le budget de vecteurs, ecrit `pkg_coeffs.vhd` puis `maj_pkg_son3d.vhd`, et affiche un bilan (positions, format, vecteurs, memoire, lignes sautees, saturations).

Le module VBA s'execute dans Excel ; il ne depend que de la bibliotheque VBA de base (pas de reference complementaire a activer). Chaque ligne porte un commentaire francais, conformement aux conventions du projet. Le fichier est en ASCII sans accents et fins de ligne CRLF pour survivre a l'import dans l'editeur VBA.

## Tests de validation effectues

L'algorithme a ete valide en transposant exactement les operations du module dans un banc JavaScript, execute sur des CSV couvrant tous les chemins du code :

- decodage float16 verifie de maniere exhaustive sur les 63 488 motifs valides (hors infini/NaN), decodage float32 verifie sur 213 376 motifs : valeurs au bit pres identiques a la reference IEEE-754 ;
- quatre CSV structurels (grille type v4.11 : 19 anneaux -90..+90 deg, azimuts comprimes en cos(elevation), azimuts non entiers, poles) aux trois formats (entier Q1.15, float16, float32), avec et sans ligne de metadonnees (heuristique) : memes positions chargees, memes anneaux detectes, memes vecteurs generes que la reference ;
- robustesse : lignes trop courtes, trop longues, coefficients illisibles sauteses avec diagnostic ; position en doublon ignoree ; espaces autour des champs acceptes ; BOM UTF-8 et fins de ligne mixtes (CRLF/LF/CR) tolerees ; elevation isolee (anneau a un point) et anneau a azimut unique traites ;
- selection d'anneaux (ex. `-90,-40,0,60,90`) : paires, vecteurs partages, ordre des agregats et bourrage `C_AZIMUTH_NULL` conformes ; taille commune = plus grand anneau ;
- exactitude des valeurs sur un CSV analytique au format entier Q1.15 (champ bilineaire) : fichiers generes identiques octet par octet a la reference ;
- sur des donnees float16/float32 tirees au hasard hors de [-1,1] (cas extreme), quelques constantes different d'un seul LSB de la reference : le module calcule la valeur exacte de la position de grille (poids d'interpolation nul) la ou la reference injecte un bruit de point flottant d'un ulp sur l'azimut ; le module est le plus exact des deux ;
- avertissement si le nombre de coefficients par canal differs de 128 (`pkg_son3d.vhd` attend `tab_128_16_typ`).

Les vecteurs partages des poles et le bourrage par `C_AZIMUTH_NULL` suivent l'usage prevu par `pkg_son3d.vhd` ; la selection par index dans le FPGA reste assuree par `../vhdl/pkg_sel_coeffs.vhd`.
