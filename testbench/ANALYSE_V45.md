# Analyse des campagnes V4.4 / V4.5 — SOFA_Emulator

**Testbench v4.5** · 12/12/2026 · [Jero6-sw/SOFA_Emulator](https://github.com/Jero6-sw/SOFA_Emulator)

Les quatre campagnes de cette génération s'exécutent sur le **script publié** (`../SOFA_Emulator.html`, extrait à la volée par `extraire_script.js` — aucune copie manuelle des fonctions à maintenir) et totalisent **49 vérifications, 0 échec** :

| Campagne | Fichier | Rapport | Vérifications |
|---|---|---|---|
| Non-régression chaîne des 7 étapes (V4.3 → V4.5) | `test_chaine_coefficients.js` | `results/resultats_chaine_coefficients.json` | 12 |
| Égalisation en champ diffus (étape 2a, V4.4) | `test_eq_champ_diffus.js` | `results/resultats_eq_champ_diffus.json` | 10 |
| Lissage temporel des coefficients (V4.5) | `test_lissage_coefficients.js` | `results/resultats_lissage_coefficients.json` | 19 |
| Structure du fichier publié | `test_structure.js` | `results/resultats_structure.json` | 8 |

## 1. Chaîne des 7 étapes : les références tiennent

L'énergie de sortie suit exactement la théorie $\text{énergie} = 2 \cdot (R_0/r)^2$ de l'étape 6, **appliquée après** la normalisation à énergie 2 de l'étape 5 :

| Distance | Gain 1/r | Énergie attendue | Mesurée |
|---|---|---|---|
| 100 % | 1 | 2 | 2,000000000 |
| 50 % | 2 | 8 | 8,000000000000018 |
| 25 % | 4 | 32 | 31,999999999999996 |
| 1 % | 10^(15/20) (plafond +15 dB) | 63,246 | 63,245553 |

Les trois premiers cas sont des égalités à l'epsilon machine près ; le cas à 1 % mesure le **plafond ±15 dB** du modèle de proximité (borne de sécurité, la valeur exacte est 2·10^(30/20) = 63,2456). La neutralisation du gain à 100 % ramène l'énergie à 2 (la case de l'étape 6 ne fait rien au point neutre), et l'égalisation en champ diffus de **module unitaire** laisse le noyau **identique bit à bit** : un module de 1 composé dans la même FFT que le shelf de proximité est un neutre parfait.

Les longueurs valident la géométrie de la chaîne : 767 = 256 + L_PROX − 1 à 44,1 kHz, et 557 = arrondi(767 × 32/44,1) après le rééchantillonnage sinc en bloc de l'étape 3. La troncature à 128 échantillons conserve l'énergie 2 (la normalisation est recalculée sur la longueur **finale**), et la quantification float16 de l'étape 7 (précision relative 2⁻¹¹ ≈ 4,9·10⁻⁴) déplace l'énergie de moins que la tolérance de 1 % : sur ce noyau, l'arrondi demi-précision tombe exactement sur l'énergie 2.

## 2. Égalisation en champ diffus : l'invariant 1/D

L'invariant fondamental de la V4.4, $eq_L(k) \cdot D_L(k) = 1$ bin à bin, est vérifié en **recalculant indépendamment** les accumulateurs d'énergie par récepteur avec la même FFT que le prétraitement : l'écart maximal à l'unité vaut **1,1·10⁻¹⁶** (un epsilon), sur les deux mappings d'oreilles (`earSwap` faux et vrai — l'inversion des récepteurs du fichier échange bien eqL/eqR). Sur le fichier factice (M = 12, N = 64), **993 bins sur 1025** portent de l'énergie ; les 32 bins exactement nuls (multiples de 64 d'un signal constant) valident le **garde-fou documenté** : égalisation laissée à 1, aucune division par zéro.

Le shelf de test (échelon spectral volontairement brutal : ×2 sous 350 Hz, ×1 au-dessus, 6 dB de boost) confirme les trois propriétés annoncées : l'**énergie 2 est conservée** (2,000000 — la normalisation de l'étape 5, recalculée après la composition 2a+2b, absorbe le boost), l'**ITD à 300 Hz est inchangé** au sens de l'artefact de pré-écho documenté (−0,703 ms → −0,668 ms, écart 0,035 ms < 0,05 ms : la coupure du pré-écho non causal à n = 0 déplace légèrement le centroïde d'un échelon spectral raide ; sur une égalisation réelle, lisse, l'écart est plus faible), et l'**énergie du grave est multipliée par 3,67** au lieu de 4 (la fuite spectrale de la fenêtre utile de 767 échantillons arrondit le partage grave/aigu d'un échelon brutal — la tolérance ±0,5 couvre ce partage sans affaiblir le test).

## 3. Lissage temporel : le fondu est exact, l'état final est le mode direct

La campagne V4.5 compile le module **tel que publié** avec des minuteries **capturées** (le temps est piloté par le test : aucun sommeil réel, exécution déterministe). Les 19 vérifications établissent :

- **Modes dégradés conformes** : case décochée ou hors lecture → affectation directe du tampon cible, aucune minuterie — comportement strictement identique aux versions antérieures.
- **Rampe exacte** : 8 paliers à 12, 24, …, 96 ms ; au palier 4, α = 0,5 donne la fusion exacte 0,5·précédent + 0,5·cible (5 et 10 sur les deux canaux), le canal le plus court est paddé de zéros (3,5 au-delà de sa longueur), et le premier palier démarre à α₁ = 0,5·(1−cos(π/8)) ≈ 0,038 — **pente nulle** aux extrémités du demi-cosinus.
- **État final identique au mode direct** : le dernier palier installe le tampon cible **exact** (identité de référence), l'état de transition est remis au repos — les exports WAV/CSV et le golden model du CSV sont hors d'atteinte du module.
- **Robustesse aux cibles successives** : une nouvelle cible en cours de fondu repart du **dernier état écrit** (mesure exacte 12,016693, reprise calculée en float32 identique), les paliers de la génération dépassée s'exécutent **sans rien écrire** (compteur de génération), `stop()` empêche toute installation, et cinq cibles successives plus rapides que la transition aboutissent quand même au **dernier pas demandé, exactement**.

Le gain théorique sur le clic est la division du saut : chaque palier ne porte que 1/8 du saut total, soit ≈ **−18 dB**, rampe du demi-cosinus en prime.

## 4. Structure : garde-fous de publication

Le script publié se compile sans erreur (`new Function`, aucun effet de bord), affiche exactement **7 blocs d'étape**, ne contient **aucun identifiant dupliqué** (42 attributs id, gabarits des blocs source compris), porte la constante `VERSION = "4.5"`, et la case de lissage est cochée par défaut **sous** la case de rotation automatique dans les trois blocs source. Enfin, **aucune ligne de code sans commentaire** (tolérances historiques documentées : lignes vides, accolades fermantes seules, `"use strict"`) — 956 lignes de script vérifiées.

## 5. Verdicts transversaux

1. **Cohérence lecture / WAV / CSV** : la chaîne testée est la fonction unique `traiterHRIR` appelée par les trois sorties — les références d'énergie et de longueur valident les trois d'un coup ; le module de lissage, qui n'écrit que des tampons intermédiaires convergents, ne peut pas les atteindre (rendus hors ligne sur les coefficients finaux).
2. **Non-régression stricte** : V4.5 ne modifie ni la chaîne (12/12), ni l'égalisation V4.4 (10/10) — les deux campagnes rejouent les références des versions précédentes sur le fichier publié actuel.
3. **Reproductibilité** : aucun aléatoire, aucune horloge réelle (minuteries capturées), aucun réseau — deux exécutions successives produisent des rapports identiques, archivés dans `results/`.
