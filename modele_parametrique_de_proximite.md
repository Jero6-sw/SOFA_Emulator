# Modèle paramétrique de proximité — considérations physiques et mathématiques

**SOFA_Emulator v4.4** · 12/12/2026 · [Jero6-sw/SOFA_Emulator](https://github.com/Jero6-sw/SOFA_Emulator)

Ce document détaille les fondements physiques et mathématiques du modèle de proximité implémenté dans `SOFA_Emulator.html` (V4.3) : curseur « Distance de rendu » (pourcentage de la distance de mesure : 100 % = point neutre depuis la V4.2) de l'étape 2 du module Rendu, actif en lecture, en export WAV et en export CSV ; le gain 1/r de l'étape 6 est neutralisable séparément par sa case à cocher.

---

## 1. Objectif et principe général

Les bases HRTF publiques (HUTUBS, ARI, RIEC…) sont mesurées en **champ lointain**, avec le haut-parleur à une distance $R_0$ de l'ordre de 1 à 2 m. Or, l'oreille humaine perçoit la distance d'une source principalement dans le **champ proche** (< 1 m), via des indices qui n'apparaissent pas à grande distance. Le but du modèle est de **recréer ces indices à partir d'une HRTF de champ lointain**, en modifiant les coefficients HRIR eux-mêmes (« prétraitement »), sans toucher au graphe audio : le convolveur reste un convolveur classique.

L'idée directrice vient de [Duda & Martens (1998)](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical) : dans le modèle de la sphère rigide, la partie **range-dépendante** de la HRTF se comporte comme un filtre de **basses fréquences** (ombre de tête croissante quand la source approche), tandis que la structure de **hautes fréquences** (pavillon) est quasi invariante avec la distance. On peut donc extrapoler une HRTF proche en appliquant à une HRTF lointaine : un gain $1/r$ et une correction grave différente par oreille.

---

## 2. Physique : les indices de distance en champ proche

### 2.1 Le gain $1/r$

Dans un milieu sans pertes, la pression d'une source ponctuelle sphérique décroît en $1/r$ (propagation en aire libre). Entre la distance de mesure $R_0$ et la distance de rendu $r$, l'écart de niveau vaut :

$$g_{dist} = 20\log_{10}\left(\frac{R_0}{r}\right) \ \text{dB}$$

C'est l'indice de distance le plus simple, mais il n'est utilisable perceptuellement que si l'auditeur connaît le niveau de la source ; à lui seul il est ambigu (Blauert, *Spatial Hearing*, MIT Press).

### 2.2 L'ILD basse fréquence : l'indice dominant

Aux **basses fréquences** (sous ~500–1000 Hz), l'onde contourne la tête par diffraction (longueur d'onde ≫ diamètre de tête) : l'ILD est faible en champ lointain. En champ proche, ce n'est plus vrai : quand la source approche du côté, l'oreille ipsi-latérale est proportionnellement **beaucoup plus proche** que l'oreille controlatérale, et le rapport des pressions directes $d_{far}/d_{near}$ devient grand, ce qui crée un ILD grave important même sous 500 Hz.

C'est l'indice de distance le plus robuste chez l'humain : les mesures psychacoustiques de Brungart montrent qu'**à 500 Hz, l'ILD d'une source latérale (90°) passe d'environ 4 dB à environ 20 dB** quand elle s'approche du champ lointain vers le champ proche ([Brungart, Rabinowitz & Durlach, 1999, JASA 106(4)](https://pubs.aip.org/asa/jasa/article-abstract/106/4/1956/556634/Auditory-localization-of-nearby-sources-II)), et que l'ILD basse fréquence est le principal indice de distance pour les sources latérales proches ([Brungart & Rabinowitz, 1999, JASA 106(3)](https://pubs.aip.org/asa/jasa/article-abstract/106/3/1465/553213/Auditory-localization-of-nearby-sources-Head)).

### 2.3 L'invariance du spectre de pavillon

Au-dessus d'environ 5 kHz, la longueur d'onde devient petite devant le pavillon : les résonances de concha et de pavillon dépendent de la **direction** d'incidence, mais très peu de la **distance** (pour $r > 25$ cm). C'est ce qui autorise l'extrapolation : on ne corrige que le grave, on ne touche pas au contenu spectral haute fréquence de la HRTF mesurée ([Duda & Martens, 1998](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical)).

### 2.4 L'ITD

La différence de temps interaurale dépend de la géométrie source-oreilles. Pour une source latérale à 90°, la différence de chemin $d_{far}-d_{near}$ **augmente** légèrement quand la source s'approche (de $\approx 2a$ en champ lointain vers $\sqrt{r^2... }$ à courte distance), mais l'effet reste faible devant l'ITD de la HRTF mesurée (quelques dizaines de µs d'écart pour la formule de Woodworth, *Experimental Psychology*, 1954). La V3.0 ne compense pas ce terme résiduel : l'ITD de la HRTF de champ lointain est conservée tel quel.

---

## 3. Géométrie : le modèle sphère rigide

La tête est modélisée par une **sphère rigide** de rayon $a$ (valeur moyenne adulte $a = 0{,}0875$ m ; les maillages 3D de [HUTUBS](https://depositonce.tu-berlin.de/handle/11303/9429) permettent de mesurer le $a$ réel par sujet).

Repère de l'émulateur (convention UI) :

| Axe | Direction |
|---|---|
| $x$ | avant |
| $y$ | droite |
| $z$ | haut |

Les oreilles sont placées sur l'axe interaural : droite en $(0, +a, 0)$, gauche en $(0, -a, 0)$. La direction de la source est le vecteur unitaire $u = (\cos\varphi\cos\theta, \cos\varphi\sin\theta, \sin\varphi)$ où $\theta$ est l'azimut (0° = avant, +90° = droite) et $\varphi$ l'élévation. La position de la source à distance $r$ est $p = r\,u$, d'où les distances exactes source-oreille :

$$d_R = \sqrt{p_x^2 + (p_y - a)^2 + p_z^2} \qquad d_L = \sqrt{p_x^2 + (p_y + a)^2 + p_z^2}$$

Cette formulation 3D gère automatiquement l'élévation (une source au zénith reste équidistante des deux oreilles, ILD nul).

*Remarque : la solution exacte de la diffraction sur sphère rigide (série de Rayleigh, reprise par [Duda & Martens, 1998](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical)) est calculable, mais elle se résume en pratique, pour la partie range-dépendante, à un comportement passe-bas du premier ordre dont la fréquence de coupure croît quand la source approche. C'est cette intuition que le modèle paramétrique exploite.*

---

## 4. Les trois corrections

### 4.1 Gain de distance global (les deux oreilles)

$$g = 20\log_{10}\left(\frac{R_0}{r}\right) \ \text{dB}, \quad \text{borné à } \pm 15 \ \text{dB}$$

nul à $r = R_0$ (aucune modification à la distance de mesure).

### 4.2 Corrections de filtrage de proximité par oreille (ILD de proximité)

La correction de chaque oreille est l'**écart de géométrie** entre la distance demandée et la distance de mesure, **ancré** sur la géométrie de référence :

$$c_L = K \cdot 20\log_{10}\left(\frac{r \cdot d_L^{(R_0)}}{d_L \cdot R_0}\right) \qquad c_R = K \cdot 20\log_{10}\left(\frac{r \cdot d_R^{(R_0)}}{d_R \cdot R_0}\right)$$

où $d_L^{(R_0)}, d_R^{(R_0)}$ sont les distances source-oreille **pour la même direction** à la distance de mesure $R_0$. Cet ancrage garantit :

- $c_L = c_R = 0$ exactement à $r = R_0$, **quelle que soit la direction** : la HRTF mesurée contient déjà l'ILD géométrique de sa propre distance de mesure, on ne le compte pas deux fois ;
- en champ proche, un ILD qui croît quand $r$ décroît (l'oreille ipsilatérale est boostée, la controlatérale atténuée).

### 4.3 Le coefficient d'ombre $K$

Le modèle géométrique pur ($K=1$) ne compte que le rapport $1/d$ des pressions directes : il **sous-estime** l'ombre de tête, car la diffraction de la sphère renforce l'atténuation de l'oreille opposée aux basses fréquences ([Duda & Martens, 1998](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical)). Le coefficient $K$ (défaut 1,5) est le **bouton de calibrage perceptuel** : avec $K = 1{,}5$, une source latérale à 25 cm produit un ILD grave d'environ 8,2 dB ; pour viser les ~15–20 dB des données de Brungart à 500 Hz on monterait $K$ vers 2–2,5. Le réglage recommandé se fait à l'écoute.

### 4.4 Bornes de sécurité

Chaque correction (gain et filtres de proximité) est bornée à $\pm 15$ dB : à $r = 0{,}25$ m ($\approx 15\ %$ du curseur) avec $R_0 = 1{,}7$ m, le gain brut serait de $+16{,}6$ dB ; il est plafonné à $+15$ dB pour éviter les surprises de niveau en très proche. À 1 % ($r = 1{,}7$ cm, source à l'intérieur de la sphère de tête modélisée), le gain brut serait de $+40$ dB : tout sature aux bornes, et le régime obtenu est un **test de dégradation**, pas un rendu physique — c'est précisément l'usage prévu de la plage 1 % à 25 %.

---

## 5. Conception du filtre

### 5.1 Filtre de proximité des graves (biquad)

Chaque correction $c_{L}, c_{R}$ est réalisée par un **filtre de proximité des graves de premier ordre** (biquad), dérivée des formules de l'[Audio EQ Cookbook de R. Bristow-Johnson](https://webaudio.github.io/Audio-EQ-Cookbook/audio-eq-cookbook.html) sous une forme simplifiée : $A = 10^{c/40}$, $\omega_0 = 2\pi f_0 / f_s$, $\alpha = \sin\omega_0/\sqrt{2}$ (soit $Q = 1/\sqrt 2$), $c_w = \cos\omega_0$ :

$$\begin{aligned}
b_0 &= A\left[(A+1) - (A-1)c_w + \alpha\right] & b_1 &= 2A\left[(A-1) - (A+1)c_w\right] \\
b_2 &= A\left[(A+1) - (A-1)c_w - \alpha\right] & a_0 &= (A+1) + (A-1)c_w + \alpha \\
a_1 &= -2\left[(A-1) + (A+1)c_w\right] & a_2 &= (A+1) + (A-1)c_w - \alpha
\end{aligned}$$

(coefficients normalisés par $a_0$ ; $f_0 = 350$ Hz). Propriétés vérifiées numériquement sur toute la plage $c \in [-15, +15]$ dB :

| Propriété | Valeur |
|---|---|
| Gain à DC ($z=1$) | exactement $10^{c/20}$ (les termes en $\alpha$ s'annulent) |
| Gain à Nyquist ($z=-1$) | 0 dB exactement (aucun effet sur l'aigu) |
| Rayon des pôles | ≤ 0,993 → stable pour tout gain de la plage |
| Transition | transition douce, effet nul au-dessus de ~1 kHz |

### 5.2 Application à phase nulle (V4.0)

Le biquad n'est **pas** appliqué par sa réponse impulsionnelle. Jusqu'à la V3.9, la RI minimum-phase du biquad était convoluée aux canaux : or un filtre d'amplitude minimum-phase entraîne un déphasage autour de sa fréquence de transition, et appliqué différemment à chaque oreille, il altérait l'ITD apparent dans le grave — à 90° et 25 cm de distance rendue (25 % de l'échelle antérieure à la V4.2), l'ITD mesuré à 300 Hz passait de −0,70 ms à −0,34 ms, alors que la solution exacte de la sphère rigide prédit un ITD de phase quasi constant avec la distance (≈ 3a/c ≈ 0,77 ms à 90°).

Depuis la V4.0, seule la **réponse en amplitude** $|H(f)|$ du biquad est appliquée, **à phase nulle** : le canal paddé de zéros (taille $M$, puissance de 2 ≥ $N + 2L_{PROX}$) est transformé par FFT, chaque bin est multiplié par le module $|H|$ — spectre réel et pair, la symétrie hermitienne du canal est préservée et le résultat est réel — puis la FFT inverse restitue le canal corrigé, fenêtré aux mêmes $N' = N + L_{PROX} - 1$ échantillons que la convolution historique (l'enroulement circulaire reste hors de la fenêtre utile).

L'ILD de proximité est strictement identique (même module, gain à DC exact) ; l'ITD ne varie pratiquement plus avec la distance (artefact résiduel < 0,08 ms à 25 cm, encore plus faible aux 25 % du curseur de la V4.2, $r = 42{,}5$ cm, mesuré à 0,06 ms, dû à la coupure du pré-écho non causal à $n=0$, limite inhérente à tout filtre à phase nulle appliqué à un signal débutant à $n=0$).

### 5.3 Prétraitement du HRIR

Le canal HRIR de chaque oreille est corrigé par le **module du filtre de proximité de son oreille, à phase nulle** :

$H^{\text{prétraité}}_{L/R}(k) = |S_{L/R}(k)| \cdot H_{L/R}(k) \qquad \text{sortie allongée : } N' = N + L_{PROX} - 1$

(pour un HRIR SOFA de 256 échantillons : $N' = 767$, FFT de $M = 2048$ points ; coût : deux FFT par canal, négligeable). Le gain $1/r$ (linéaire $= 10^{g/20}$) est appliqué **séparément**, après normalisation (voir §6.1).

---

## 6. Intégration dans SOFA_Emulator

### 6.1 Ordre de traitement (chaîne en 7 étapes, identique en lecture, export WAV et export CSV)

Le pipeline de `traiterHRIR()` (après `getHRIR()`, étape 1 d'acquisition) est :

1. `getHRIR()` : HRIR interpolé (3 points les plus proches, existant V2.x) — **étape 1, acquisition** ;
2. **prétraitement** : 2a égalisation en champ diffus puis 2b filtres de proximité, intégrés aux canaux à phase nulle par FFT sur les modules composés (`pretraiterProximite` ; détail dans [Egalisation_en_champ_diffus.md](Egalisation_en_champ_diffus.md)) ;
3. rééchantillonnage (sinc fenêtré ou linéaire) si la fréquence cible diffère de celle du SOFA ;
4. **troncature temporelle** : nombre d'échantillons par position fixé par l'utilisateur (fondu de sortie en demi-cosinus, 0 ou plus grand que la longueur disponible = coefficients complets) ;
5. **normalisation d'énergie** calculée sur la longueur finale (énergie 2 sur L+R, soit l'unité par oreille en moyenne depuis la V4.3, préserve l'ILD ; l'amplitude est constante quel que soit le paramètre de troncature, et la sortie stéréo est au niveau de l'entrée mono envoyée direct sur les deux oreilles) ;
6. **gain de distance $1/r$** appliqué **après** la normalisation, neutralisable par la case à cocher « Appliquer le gain 1/r » du module Rendu (gain unitaire, la chaîne reste à 7 étapes) ;
7. quantification float16 (si sélectionnée), en **dernier**.

La case « Activer la spatialisation » de l'étape 1 (V4.3) court-circuite la convolution : chaque source mono est envoyée direct sur les deux oreilles (noyau identité), sans passer par la chaîne des 7 étapes — l'export WAV suit l'état de la case, l'export CSV est désactivé (les coefficients de proximité ne jouent pas).

Le point 6 est crucial : la normalisation d'énergie (étape 5) rendrait le gain $1/r$ inutile si elle était appliquée après lui ; l'ordre normalisation → gain garantit que le niveau de distance survit, tout en conservant l'ILD (la normalisation est commune aux deux oreilles). La quantification float16 s'applique en dernier : **le CSV exporté est exactement le signal qui joue**, correction de proximité comprise.

### 6.2 Export CSV

Chaque position mesurée $m$ du fichier SOFA est prétraitée individuellement :

- l'azimut SOFA (antihoraire) est converti en convention UI : $\theta_{UI} = -\text{azimut}_{SOFA}$ ;
- les corrections sont calculées pour $(\theta_{UI}, \text{élévation}, r)$ de cette position ;
- l'ordre des oreilles du fichier (`earSwap`, détecté via `ReceiverPosition`) est respecté : le canal récepteur 1 reçoit le filtre de proximité de l'oreille qu'il représente réellement ;
- les colonnes de coefficients comptent $\min(p,\ N + L_{PROX} - 1)$ valeurs par canal ($p$ = échantillons par position, par défaut $N$ du .sofa), et une ligne de métadonnée `# distance de rendu` documente le modèle appliqué.

### 6.3 Export WAV

Le rendu hors ligne (`OfflineAudioContext`) passe par le même `hrirBuffer()` : l'export WAV est donc identique à l'écoute. La durée du rendu intègre la queue du filtre de proximité ($+L_{PROX}$ échantillons).

---

## 7. Paramètres

| Constante | Valeur défaut | Rôle / calibrage |
|---|---|---|
| `TETE_A` ($a$) | 0,0875 m | rayon de tête ; mesurable sur le maillage 3D du sujet (HUTUBS) |
| `R0` | 1,7 m | distance de mesure de la HRTF ; **à ajuster selon le fichier utilisé** (HUTUBS ≈ 1,7 m, vérifier la documentation du jeu ; l'erreur n'affecte que le gain global, pas l'ILD) ; depuis la V4.2, 100 % du curseur correspond exactement à $R_0$ (point neutre) |
| `K_OMBRE` ($K$) | 1,5 | coefficient d'ombre : **réglable au curseur de l'étape 2 depuis la V4.1** (0 à 3, défaut 1,5 ; 1 = géométrie pure, 2–2,5 = données de Brungart) |
| `FREQ_PROX` ($f_0$) | 350 Hz | fréquence de transition du filtre de proximité (correction pleine en dessous, nulle au-dessus de ~1 kHz) |
| `L_PROX` | 512 échant. | longueur de la queue de correction de proximité (~10,7 ms à 48 kHz) |
| borne | ±15 dB | plafond de sécurité de chaque correction |

Plage du curseur : 1 % à 200 % (pas 1 % ; depuis la V4.2, distance $r = R_0 \times$ pourcentage/100, soit 0,017 à 3,4 m ; **100 % = $R_0$ = point neutre exact** : gain nul et corrections nulles dans toute direction, décocher la case du gain 1/r n'y change rien). En dessous de ~5 % ($r < a$, rayon de tête), la source entre dans la sphère modélisée : toutes les corrections saturent à $\pm 15$ dB et le régime est un test de dégradation, pas un rendu physique. À $r \geq 1{,}5$ m ($\geq 88\ %$ du curseur), toutes les corrections sont < 1 dB : l'effet s'éteint naturellement, sans fondu artificiel. Le gain de distance (1/r, point 6 de la chaîne) peut être neutralisé par la case à cocher « Appliquer le gain 1/r » : les filtres de proximité restent appliqués, seule la composante 1/r est retirée (test A/B immédiat à l'écoute).

---

## 8. Validation numérique (bac à sable, 48 kHz)

| Test | Attendu | Obtenu |
|---|---|---|
| Source devant (0°), 25 cm | corrections symétriques, gain +15 dB (plafonné) | $c_L = c_R = -0{,}74$ dB, gain +15 dB ✓ |
| Source latérale (90°), 25 cm | oreille proche boostée, opposée atténuée | $c_R = +4{,}92$, $c_L = -3{,}26$, ILD grave **8,18 dB** ✓ |
| À la distance de mesure $R_0$ (toute direction) | corrections nulles | $c_L = c_R = 0$ exactement (0°, 37°/−42°, 90°) ✓ |
| Point neutre à 100 % du curseur (V4.2, toute direction) | gain 0 dB, corrections nulles, A/B sans effet | $g = 0$, $c_L = c_R = 0$ à $10^{-9}$ près, noyaux identiques ✓ |
| Niveau de sortie vs mixage direct (V4.3) | source au centre à 0 dB du direct | énergie 2 (1 par oreille), bruit blanc : ±0,04 dB, gain maître unité ✓ |
| Égalisation en champ diffus (V4.4) | décochée : sorties identiques aux références ; $D(k) \cdot 1/D(k) = 1$ bin à bin (oreilles droites/gauches, `earSwap` inclus) ; énergie 2 conservée ; ITD intact | exact : écarts $10^{-9}$ en décoché, 993 bins vérifiés à l'unité, énergie 2,000 avec un shelf de 6 dB, ITD à l'artefact de pré-écho près ✓ |
| À 2 m | effet résiduel négligeable | ±0,1 dB, gain −1,41 dB ✓ |
| Gain DC du filtre de proximité | $10^{c/20}$ | exact au centième de dB ✓ |
| Longueur de canal prétraité | $256 + 511 = 767$ | 767 ✓ |
| Identité à $R_0$ (prétraitement d'un HRIR test) | gain seul | écart max $2{,}5\cdot10^{-3}$ ✓ |
| Stabilité biquad ($c \in [-15,+15]$ dB) | pôles < 1 | rayon ≤ 0,993 ✓ |

## 9. Limites connues et pistes d'amélioration

1. **Sphère vs tête réelle** : le modèle ignore torse et pavillon ; justifié par l'invariance en distance du pavillon (§2.3), mais la transition grave n'est pas la solution exacte de Rayleigh. Une version calculant la série complète (ou tabulée depuis [Duda & Martens, 1998](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical)) affinerait la forme du filtre.
2. **Pas de compensation d'ITD résiduelle** (§2.4) : quelques dizaines de µs, négligeables en première approche ; un `DelayNode` asymétrique l'ajouterait.
3. **Distance globale, pas par source** : choix de la V3.0 (un seul curseur, désormais à l'étape 2 du module Rendu) ; l'extension par source est triviale (une correction par source).
4. **Clics au changement brusque de distance** : le noyau du convolveur est remplacé d'un bloc (comme pour la rotation) ; le crossfade à deux convolveurs par source traiterait simultanément les craquements de rotation (voir `Craquements.md`).
5. **Calibrage de $K$** : la valeur 1,5 donne ~8 dB d'ILD grave à 25 cm en latéral ; les données humaines ([Brungart et al., 1999](https://pubs.aip.org/asa/jasa/article-abstract/106/4/1956/556634/Auditory-localization-of-nearby-sources-II)) montrent jusqu'à ~20 dB à 500 Hz ; le réglage final doit se faire à l'écoute, éventuellement contre des mesures champ proche humaines ([SCUT, JASA-EL 2018](https://pubs.aip.org/asa/jasa/article/143/3/EL194/609761/Near-field-head-related-transfer-function)).
6. **Reverbération** : le modèle simule une source en champ libre ; la perception de distance dépend aussi du rapport son direct/réverbéré (non traité ici).

---

## 10. Références

- Duda, R. O., & Martens, W. L. (1998). *Range dependence of the response of a spherical head model.* JASA 104(5), 3048–3058. DOI 10.1121/1.423886 — [lien éditeur](https://pubs.aip.org/asa/jasa/article-abstract/104/5/3048/560609/Range-dependence-of-the-response-of-a-spherical)
- Brungart, D. S., & Rabinowitz, W. M. (1999). *Auditory localization of nearby sources. Head-related transfer functions.* JASA 106(3), 1465–1479. DOI 10.1121/1.427180 — [lien éditeur](https://pubs.aip.org/asa/jasa/article-abstract/106/3/1465/553213/Auditory-localization-of-nearby-sources-Head)
- Brungart, D. S., Rabinowitz, W. M., & Durlach, N. I. (1999). *Auditory localization of nearby sources. II. Localization of a broadband source.* JASA 106(4 Pt 1), 1956. — [lien éditeur](https://pubs.aip.org/asa/jasa/article-abstract/106/4/1956/556634/Auditory-localization-of-nearby-sources-II) (données ILD 500 Hz : 4 → 20 dB à 90°)
- Brungart, D. S., Rabinowitz, W. M., & Durlach, N. I. (1996). *Auditory localization of a nearby point source.* JASA 100(4 Suppl.), 2593.
- Bristow-Johnson, R. *Cookbook formulae for audio EQ biquad filter coefficients* — [Audio EQ Cookbook](https://webaudio.github.io/Audio-EQ-Cookbook/audio-eq-cookbook.html)
- Brinkmann, F., Dinakaran, M., Pelzer, R., Grosche, P., Voss, D., Seipl, F., & Weinzierl, S. (2019). *A Cross-evaluated Database of Measured and Simulated HRTFs Including 3D Head Meshes, and Anthropomorphic Features* (HUTUBS). J. Audio Eng. Soc., DOI 10.14279/depositonce-8487 — [dépôt](https://depositonce.tu-berlin.de/handle/11303/9429) (licence CC BY 4.0)
- Yu, G., Xie, L., et al. (2018). *Near-field head-related transfer-function measurement and database of human subjects.* JASA-EL 143(3), EL194 — [lien éditeur](https://pubs.aip.org/asa/jasa/article/143/3/EL194/609761/Near-field-head-related-transfer-function) (base champ proche, 56 sujets)
- Blauert, J. *Spatial Hearing: The Psychophysics of Human Sound Localization.* MIT Press (référence générale).
- Woodworth, R. S., & Schlosberg, H. (1954). *Experimental Psychology.* Holt, Rinehart & Winston (formule ITD de Woodworth).

---

*SOFA_Emulator est un fichier HTML unique (lecteur SOFA NetCDF-3, convolution binaurale Web Audio, export WAV/CSV). Ce modèle est implémenté dans les fonctions `distOreilles`, `correctionsProximite`, `biquadProximite`, `fftTab`, `moduleProximite`, `phaseNulleCanal` et `pretraiterProximite` de `SOFA_Emulator.html`, chaque ligne commentée en français.*
