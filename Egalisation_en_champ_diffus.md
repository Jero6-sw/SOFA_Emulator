**SOFA_Emulator v4.4** · 12/12/2026 · [Jero6-sw/SOFA_Emulator](https://github.com/Jero6-sw/SOFA_Emulator)

# Égalisation en champ diffus (étape 2a)

## 1. Le problème : la coloration du rendu générique

Un fichier SOFA mesure la réponse de la tête d'un seul sujet (ou d'une tête artificielle) dans une seule salle, à une seule distance. Le rendu binaural construit avec ces HRIR hérite donc d'un **timbre moyen** propre au fichier : la réponse en Champ Libre du sujet dans la direction de la mesure, avec ses résonances de conduit auditif, ses creux d'épaule et la coloration de la pièce de mesure. Convolué avec n'importe quel son, ce timbre se superpose au signal : la voix devient plus sourde ou plus métallique qu'à l'écoute au casque du fichier original, et cette coloration ne porte **aucune information directionnelle** — elle est à peu près la même dans toutes les directions.

C'est la cause la plus fréquente de l'impression de « rendu dénaturé » avec des fichiers HRTF génériques (HUTUBS, SONICOM, etc.) : l'auditeur compare le timbre à sa référence interne, et l'écart constant masque les véritables indices spatiaux.

## 2. La référence : le champ diffus

La grandeur qui résume ce timbre moyen est la **réponse en champ diffus** de chaque oreille, la moyenne des modules au carré sur toutes les positions mesurées du fichier :

$$D_{L}(f) = \sqrt{\frac{1}{M} \sum_{m=1}^{M} |H_{L,m}(f)|^2} \qquad D_{R}(f) = \sqrt{\frac{1}{M} \sum_{m=1}^{M} |H_{R,m}(f)|^2}$$

où $M$ est le nombre de positions du fichier et $H_{L,m}$, $H_{R,m}$ les HRTF mesurées (une FFT par oreille et par position, sur la même taille de transformée que le prétraitement de l'étape 2). $D(f)$ est l'enveloppe fixe du fichier : ce qui reste quand on efface les directions. L'égalisation en champ diffus applique le module inverse $1/D(f)$ à chaque coefficient :

$$|H'(f)| = \frac{|H(f)|}{D(f)}$$

**Seul le module est modifié, à phase nulle** : aucun décalage temporel n'est introduit, l'ITD et la forme d'onde fine de chaque direction restent intactes.

## 3. Pourquoi cela décolore sans détruire la spatialisation

- **L'enveloppe fixe est retirée, les écarts directionnels sont conservés.** Après égalisation, la moyenne des modules au carré du fichier vaut 1 à toutes les fréquences : deux fichiers SOFA différents (HUTUBS, KEMAR, FABIAN…) produisent désormais le même timbre moyen. En revanche, pour une direction donnée, l'écart $|H(f)|/D(f)$ par rapport à la moyenne — c'est-à-dire précisément l'information directionnelle spectrale (filtre en peigne du pavillon, ombre de la tête) — est inchangé.
- **La résonance de conduit ne compte plus double.** Au casque, le conduit de l'auditeur résonne à sa propre fréquence ; si la HRTF du fichier contient aussi celle du sujet mesuré, la résonance est appliquée deux fois. L'égalisation ramène cette région vers un module moyen unitaire, ce qui atténue le phénomène.
- **C'est la calibration standard du binaural.** Les synthétiseurs binauraux de référence égalisent leurs HRIR par le champ diffus avant de les déformer par la réponse de l'enceinte ou de la pièce (Møller 1992) ; Wenzel, Arruda et Kistler (1993) montrent que les HRTF non individualisées égalisées donnent une localisation comparable à celles du sujet lui-même dans la plupart des directions.

## 4. Implémentation dans SOFA_Emulator (V4.4)

- **Calcul unique au chargement du fichier** : `calculerEqDiffus()` parcourt les $M$ positions du SOFA, accumule l'énergie de chaque bin FFT par oreille (en respectant l'inversion d'oreilles détectée `earSwap`), en déduit $D_L$, $D_R$ et mémorise les modules $1/D$ (garde-fou : bin vide → aucune correction).
- **Composition dans la même FFT que les filtres de proximité** : à l'étape 2, les modules se composent $|H| = (1/D) \cdot |\text{shelf de proximité}|$ avant l'unique transformée à phase nulle — une seule FFT pour les volets 2a et 2b, aucune phase ajoutée, ITD intact.
- **La normalisation d'énergie de l'étape 5 est recalculée après coup** : l'égalisation change l'énergie des coefficients, la cible reste l'énergie 2 (unitaire par oreille en moyenne), le niveau de sortie est donc inchangé.
- **Case à cocher à l'étape 2** : « Égalisation en champ diffus (2a) », active par défaut ; l'état s'applique de façon identique à la lecture, à l'export WAV et à l'export CSV (mention dans l'en-tête).
- **Bypass de la spatialisation (étape 1)** : décoché, le noyau Dirac identité ne subit aucune égalisation — la référence de niveau reste le fichier original.

## 5. Propriétés vérifiées numériquement

- Égalisation décochée (ou module unitaire) : sorties strictement identiques aux références V4.3 (énergies 2 / 8 / 32 / 63,2 aux distances 100 / 50 / 25 / 1 %, point neutre du gain à 100 %, troncature, longueurs 767/557).
- $D_L(k) \cdot 1/D_L(k) = 1$ bin à bin, y compris avec inversion d'oreilles (`earSwap`).
- Énergie de sortie conservée à 2 avec une égalisation en marche d'escalier de 6 dB dans le grave (la normalisation de l'étape 5 absorbe le changement de niveau).
- ITD mesuré à 300 Hz inchangé au sens de l'artefact de pré-écho documenté (écart < 0,05 ms avec un échelon spectral volontairement brutal ; lisse sur un vrai fichier, l'écart est plus faible).

## 6. Limites

- L'égalisation **ne crée pas d'indices de pavillon** : elle retire la coloration, elle ne rapproche pas les HRTF de celles de l'auditeur. Dans le plan médian (devant/derrière/haut/bas), où l'ITD et l'ILD sont nuls, la localisation dépend des indices de pavillon 4–10 kHz que seule une HRTF adaptée fournit.
- **Pour la spatialisation devant la tête** (audio de communication, voix), l'ordre d'efficacité est : sujet appairé ≈ tête artificielle ≫ sujet quelconque ≫ moyenne inter-sujets — éviter les HRTF moyennées sur plusieurs sujets, qui gomment les encoches individuelles du pavillon.
- Jeux recommandés : sujets individuels de [HUTUBS](https://depositonce.tu-berlin.de/handle/11303/9429) (dont les têtes artificielles FABIAN, sujets 1 et 96), KEMAR du [MIT](https://sound.media.mit.edu/resources/KEMAR.html), têtes artificielles de la [TU Berlin / SOFA conventions](https://www.sofaconventions.org/mediawiki/index.php/Files), Viking ([documentation](https://sofacoustics.org/data/database/viking/documentation.pdf)), [SONICOM](https://www.sonicom.eu/tools-and-resources/hrtf-dataset/).

## 7. Références

- H. Møller, « Fundamentals of binaural technology », *Applied Acoustics* 36, 1992. DOI 10.1016/0003-682X(92)90046-U.
- E. M. Wenzel, M. Arruda, D. J. Kistler, « Localization using nonindividualized head-related transfer functions », *JASA* 94(1), 111–123, 1993.
- F. Brinkmann, M. Marschall et al., « A high-resolution and high-accuracy HRTF database (HUTUBS) », *JAES*, 2019. DOI 10.14279/depositonce-8487.
