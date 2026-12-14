# Convolution binaurale — principe, traitement mathématique et implémentations

**SOFA_Emulator v4.11** · 12/12/2026 · [Jero6-sw/SOFA_Emulator](https://github.com/Jero6-sw/SOFA_Emulator)

Ce document détaille la convolution binaurale telle qu'utilisée par l'émulateur : principe physique et mathématique, synoptique général du traitement, implémentation en **JavaScript/Web Audio** (celle du fichier `SOFA_Emulator.html`), et volet **DSP/FPGA** pour une éventuelle réalisation matérielle.

---

## 1. Principe

### 1.1 Le problème physique

Une onde sonore émise par une source traverse la tête, le torse et le pavillon de l'auditeur avant d'atteindre chaque tympan. Ce chemin acoustique se comporte comme un **filtre linéaire invariant dans le temps** (LTI) : il atténue et retarde certaines fréquences différemment pour chaque oreille selon la direction de la source. Mesuré dans une chambre anéchoïque avec des micros placés dans les conduits auditifs, ce filtre a pour réponse impulsionnelle la **HRIR** (*Head-Related Impulse Response*), paire de signaux $(h_L, h_R)$ typiquement de 128 à 1024 échantillons.

La convolution binaurale consiste à **rejouer ce filtrage sur un son sec** : si $x(n)$ est le signal mono de la source, le signal à écouter au casque est

$$y_L(n) = \sum_{k=0}^{N-1} h_L(k)\, x(n-k) \qquad y_R(n) = \sum_{k=0}^{N-1} h_R(k)\, x(n-k)$$

Le cerveau retrouve la direction à partir des différences entre $y_L$ et $y_R$ (ITD, ILD, spectre de pavillon). C'est la technique établie par [Wightman & Kistler (1989)](https://pubs.aip.org/asa/jasa/article-abstract/85/2/858/807019/Headphone-simulation-of-free-field-listening-I?redirectedFrom=fulltext) et revue par [Møller (1992)](https://www.sciencedirect.com/science/article/pii/0003682X9290046U).

### 1.2 Le domaine fréquentiel

La convolution temporelle est un produit dans le domaine fréquentiel :

$$y = x * h \quad \Longleftrightarrow \quad Y(f) = X(f)\, H(f)$$

où $H(f)$ est la **HRTF** (*Head-Related Transfer Function*), transformée de Fourier de la HRIR. Les deux vues sont équivalentes : la HRTF est la version fréquentielle (gain et phase par fréquence), la HRIR la version temporelle (utilisée pour la convolution).

### 1.3 La dimension spatiale

La HRIR dépend de la position de la source $(\theta, \varphi, r)$. Une base HRTF (SOFA) fournit $M$ positions mesurées ; pour une position quelconque, l'émulateur :

1. **interpole** les 3 mesures les plus proches (pondération inverse de la distance angulaire) :

$$h(\theta,\varphi) = \sum_{i \in \{\text{3 plus proches}\}} w_i\, h_i \qquad w_i = \frac{1/(d_i + \varepsilon)}{\sum_j 1/(d_j + \varepsilon)}$$

2. applique le **modèle de proximité paramétrique** (voir [modele_parametrique_de_proximite.md](modele_parametrique_de_proximite.md)) : filtres de proximité des graves $s_L, s_R$ intégrés à la HRIR par prétraitement à phase nulle (V4.0), et gain de distance $g$ :

$$h^{\text{prétraité}}_{L/R} = h_{L/R} * s_{L/R}, \qquad y_{L/R} = g \cdot (x * h^{\text{prétraité}}_{L/R})$$

---

## 2. Synoptique général du traitement mathématique

### 2.1 Chaîne complète

```mermaid
flowchart LR
    X["Son sec mono<br/>x(n)"] --> P["Position (az, el)<br/>+ distance"]
    P --> S["Base SOFA<br/>M positions mesurées"]
    S --> I["① Acquisition<br/>sélection + interpolation<br/>3 points les plus proches"]
    I --> C["② Prétraitement<br/>2a : égalisation en champ diffus<br/>2b : filtres de graves à phase nulle<br/>(distance %, coefficient d'ombre K)"]
    C --> R["③ Rééchantillonnage<br/>(si fs différente)"]
    R --> T["④ Troncature + fondu<br/>(paramètre utilisateur)"]
    T --> N["⑤ Normalisation<br/>énergie 2 (1/oreille)"]
    N --> G6["⑥ Gain 1/r<br/>(neutralisable)"]
    G6 --> Q["⑦ Quantification<br/>float16 / float32"]
    Q --> CL["Convolution gauche<br/>yL = x * hL"]
    Q --> CR["Convolution droite<br/>yR = x * hR"]
    X --> CL
    X --> CR
    CL --> GS["Gain source"]
    CR --> GS
    GS --> M["Mixage maître<br/>(3 sources A/B/C)"]
    M --> O["Sortie stéréo casque<br/>(yL, yR)"]
```

**Bypass de spatialisation (V4.3).** La case « Activer la spatialisation » de l'étape 1 remplace le noyau de chaque convolveur par un Dirac stéréo à $n=0$ ($y_L = y_R = x$) : chaque source mono est mixée et envoyée direct sur les deux oreilles, sans convolution — même graphe audio, même gain de source et même mixage. L'export WAV suit l'état de la case ; l'export CSV est désactivé (les coefficients exportés doivent être ceux qui jouent réellement). C'est la référence de niveau exacte du même fichier joué par un player.

### 2.2 Complexité et voie rapide FFT

La convolution directe coûte $N$ multiplications-accumulations (MAC) par échantillon et par canal. Pour un noyau $N = 767$ (HRIR de 256 prétraitée par le filtre de proximité de 512) en stéréo et 3 sources :

$$\text{charge} = 48\,000\ \text{Hz} \times 767 \times 2 \times 3 \approx 221\ \text{MMAC/s}$$

Avec la troncature paramétrable (étape 4), $N$ devient $\min(p,\ 767)$ : à $p = 128$ la charge tombe à ~37 MMAC/s, à $p = 64$ à ~18 MMAC/s — la fenêtre de sortie réduit linéairement le coût de la convolution directe et la taille des blocs FFT de la convolution partitionnée.

La **convolution partitionnée par FFT** (overlap-add / overlap-save) réduit ce coût : pour un noyau $N$ traité par blocs de taille $B$, le coût devient $O(\log B)$ par échantillon. L'efficacité et les contraintes de latence des variantes (uniforme, non uniforme, à délais) sont traitées en détail par [Wefers (2015)](https://doi.org/10.20381/ruor-7651). Règle pratique : la convolution directe est plus efficace pour les très petits noyaux ($N \lesssim 64$), la FFT l'emporte au-delà.

### 2.3 Traitement des coefficients : chaîne séquentielle en 7 étapes (hors temps réel)

Avant la convolution temps réel, les coefficients subissent une chaîne de préparation **strictement séquentielle** (c'est le travail « hors ligne » de l'émulateur, réalisé par la fonction `traiterHRIR`, identique pour la lecture, l'export WAV et l'export CSV ; l'étape 2 se décline en deux volets : **2a égalisation en champ diffus** puis **2b filtres de proximité**) :

| Étape | Opération | Effet mathématique |
|---|---|---|
| 1 | **Acquisition du .sofa** | lecture NetCDF-3 (AES69) + interpolation 3 points : $h = \sum w_i h_i$ |
| 2a | **[Égalisation en champ diffus](Egalisation_en_champ_diffus.md)** | module $1/D(f)$ appliqué à phase nulle, $D$ = moyenne énergétique des modules sur les $M$ positions du fichier (V4.4), calculée une seule fois au chargement, case à cocher de l'étape 2 |
| 2b | **[Prétraitement proximité](modele_parametrique_de_proximite.md)** | modules composés dans la même FFT : $|H| = (1/D) \cdot |\text{shelf}|$, filtres de proximité des graves à phase nulle (V4.0), noyau allongé de $L_{prox}-1$ ; pilotés par le curseur de distance et le coefficient d'ombre $K$ (V4.1, défaut 1,5), interface : étape 2 du module Rendu |
| 3 | **Rééchantillonnage** (si besoin) | sinc fenêtré (Blackman, 65 taps) ou linéaire, vers la fréquence cible |
| 4 | **Troncature temporelle** | nombre d'échantillons par position $p$ fixé par l'utilisateur (module Rendu) : fenêtre plate puis fondu de sortie en demi-cosinus sur $F = \min(16,\ N/4)$ échantillons ; aucun fenêtrage si $p$ atteint ou dépasse la longueur disponible |
| 5 | **Normalisation d'énergie** | $h \leftarrow \sqrt{2}\, h / \sqrt{\sum (h_L^2 + h_R^2)}$, calculée sur la **longueur finale** (après troncature) : énergie totale 2, soit l'**unité par oreille en moyenne** (V4.3) — une source au centre sort au niveau de l'entrée mono envoyée direct sur les deux oreilles ; ILD préservé (gain commun), amplitude constante quel que soit $p$ |
| 6 | **Gain de distance** | $h \leftarrow g \cdot h$ avec $g = R_0/r$, appliqué APRÈS la normalisation (sinon celle-ci l'annulerait) ; distance réglée par le même curseur que l'étape 2 : pourcentage de 1 % à 200 % de la distance de mesure, $r = R_0 \times$ pourcentage/100 (V4.2 : 100 % = $R_0$, point neutre exact — gain nul et filtres de proximité inactifs dans toute direction, décocher la case n'y change rien ; 1 % = test de dégradation en extrême proche, corrections bornées à ±15 dB) ; gain neutralisable par case à cocher du module Rendu (interface : étape 6 ; l'étape reste présente, gain unitaire, chaîne inchangée à 7 étapes) |
| 7 | **Quantification** | float16 IEEE-754 aller-retour si sélectionné, en DERNIER : toutes les valeurs sont exactement sur la grille (lecture, WAV et CSV identiques) |

**Détails de l'étape 4 (troncature paramétrable) et de l'ordre de la chaîne.** L'utilisateur choisit $p$ (« Échantillons par position », module 3 Rendu) ; par défaut, au chargement d'un fichier, $p$ prend la valeur définie dans le .sofa ($p = N$, la longueur native mesurée) ; $p = 0$ ou champ vide signifie « coefficients complets ». Le canal tronqué vaut

$$\tilde{h}(i) = h(i) \cdot w(i), \quad 0 \le i < N = \min(p,\ \text{longueur après étapes 2--3}), \qquad w(i) = \begin{cases} 1 & i < N-F \\ \tfrac{1}{2}\!\left[1 + \cos\!\big(\pi\,\tfrac{i-(N-F)}{F}\big)\right] & i \ge N-F \end{cases}$$

- l'**attaque n'est jamais modifiée** : le début de la HRIR (donc l'ITD et les premières réflexions du pavillon) reste intact, seul un fondu de sortie termine le noyau — c'est ce fondu qui supprime le clic de fin de réponse ;
- **l'ordre des étapes garantit une amplitude constante** : la normalisation d'énergie (étape 5) étant calculée sur la longueur finale, après la troncature, l'énergie du noyau rendu est unitaire quel que soit $p$ — raccourcir les coefficients ne change plus le niveau d'écoute (c'était le défaut de l'ordre initial V3.1/V3.2, où la normalisation précédait la troncature) ;
- la longueur utile du noyau devient $\min(p,\ \mathrm{round}((N + L_{prox} - 1)\, f_s^{out}/f_s^{sofa}))$ après rééchantillonnage éventuel, ce qui réduit proportionnellement la charge de convolution (§2.2) — la longueur annoncée par l'émulateur (en-têtes CSV, statistiques, contexte d'export WAV) est exactement celle produite par la chaîne ;
- raccourcir une HRIR à 256 ou même 128 échantillons est une pratique documentée (les queues de HRIR, sous le seuil d'audibilité, sont négligeables) : voir le cours pyfar/TU Berlin sur le traitement des HRTF ([pyfar OER](https://pyfar-oer.readthedocs.io/en/latest/oer/courses/Virtual_Acoustic_Reality_TUB/hrtf_processing/hrtf_processing.html), section *HRTF processing*, « HRIRs shortened to 256 or even 128 samples ») ; cette recommandation vaut pour la localisation de HRIR brutes à 44,1/48 kHz, et la frontière quantitative (ce que la troncature préserve et ce qu'elle abîme selon la bande) est détaillée en §2.4 ;
- **précision** : la quantification (étape 7) étant la dernière opération, toutes les valeurs — y compris celles du fondu de sortie — sont exactement sur la grille float16 : lecture, export WAV et export CSV restent identiques valeur à valeur (*golden model* : vecteur de test de référence exact).

### 2.4 Longueur des coefficients : effet quantitatif sur le spectre

La garantie « l'attaque n'est jamais modifiée » (étape 4) protège la **localisation**, pas le **timbre**. Cette section quantifie l'effet du nombre de coefficients $p$ sur le contenu spectral et explique le seuil observé à l'écoute à 32 kHz : en dessous d'environ 128 échantillons par position, le signal est nettement dénaturé. Trois mécanismes se superposent.

**a) Résolution spectrale de la fenêtre.** Tronquer à $p$ échantillons (fondu compris) revient à multiplier la RI par une fenêtre de durée $T = p/f_s$ ; dans le domaine fréquentiel, la réponse devient $H(f)$ convoluée au spectre de la fenêtre, et toute structure plus fine que le lobe principal n'est plus résolue. Largeurs mesurées sur la fenêtre réelle de l'étape 4 (plate puis fondu de 16 échantillons), à 32 kHz :

| $p$ | durée | lobe à −6 dB (≈ $f_s/2p$) | premiers zéros (± $f_s/p$) |
|---|---|---|---|
| 64 | 2,0 ms | 249 Hz | 500 Hz |
| 128 | 4,0 ms | 118 Hz | 250 Hz |
| 192 | 6,0 ms | 77 Hz | 167 Hz |
| 256 | 8,0 ms | 58 Hz | 125 Hz |

**b) Le grave vit dans la queue.** Établir une composante à la fréquence $f$ demande une à deux périodes, soit une durée de $1/f$ à $2/f$ : à 350 Hz, 2,9 à 5,7 ms, c'est-à-dire 92 à 182 échantillons à 32 kHz. Or le filtre de proximité (étape 2) est intégré aux canaux **avant** la troncature : à forte correction (+15 dB), sa propre RI concentre son énergie à 90 % en 2,8 ms (89 échantillons), 99 % en 5,8 ms (186) et 99,9 % en 9,8 ms (312) à 32 kHz. Sous ~180 échantillons (moins de deux périodes à 350 Hz), la correction grave n'a tout simplement pas la place de s'établir.

**c) La normalisation déplace le timbre, pas le niveau.** L'étape 5 garantit une énergie constante : l'énergie grave coupée est « rendue » par le gain global de normalisation, au profit relatif du médium et de l'aigu. Le niveau d'écoute est conservé mais le spectre s'éclaircit : c'est le « dénaturé » observé, d'autant plus net que la distance de rendu est courte (corrections fortes).

**Mesure sur la chaîne réelle (32 kHz).** HRIR synthétique de 256 échantillons à 44,1 kHz (6 modes amortis de 350 Hz à 12 kHz, ITD 0,23 ms, fin fondue en demi-cosinus, cas délibérément riche en grave tardif), prétraitée puis rééchantillonnée en bloc à 32 kHz : la référence complète fait 557 échantillons. Le tableau donne l'écart en dB du module de la réponse tronquée par rapport à la complète, en RMS par bande, sur une grille logarithmique de 20 Hz à 15 kHz ne comptant que les fréquences où la référence est à moins de 40 dB de son maximum ; distance de rendu 100 %, point neutre depuis la V4.2 (gain 1/r nul, filtres de proximité inactifs) :

| $p$ (durée) | RMS 0,1–0,5 kHz | RMS 0,5–2 kHz | RMS 2–8 kHz | RMS 8–15 kHz | écart max |
|---|---|---|---|---|---|
| 32 (1,0 ms) | 11,4 | 8,0 | 6,1 | 6,3 | 32,2 |
| 64 (2,0 ms) | 9,9 | 7,4 | 3,0 | 2,6 | 29,6 |
| 96 (3,0 ms) | 9,6 | 6,1 | 1,9 | 1,6 | 31,9 |
| 128 (4,0 ms) | 8,2 | 4,1 | 0,8 | 0,7 | 29,3 |
| 160 (5,0 ms) | 4,0 | 5,0 | 0,4 | 0,5 | 17,2 |
| 192 (6,0 ms) | 0,6 | 0,1 | 0,1 | 0,1 | 3,3 |
| 256 (8,0 ms) | 0,2 | 0,0 | 0,0 | 0,0 | 0,9 |

Lecture :

- **la dégradation est d'abord grave** : dès $p = 128$, le médium et l'aigu sont quasi intacts (≤ 0,8 dB RMS : leur contenu vit dans l'attaque, jamais modifiée) alors que le grave garde ~8 dB d'écart, car 128 échantillons ne font que 1,4 période à 350 Hz : la correction de proximité n'a pas fini de s'établir ;
- **la falaise à ~192 échantillons** coïncide avec le point à 99 % d'énergie de la RI du filtre de proximité (5,8 ms) : en dessous, la coupure retire du grave utile ; au-dessus, il ne reste que la queue résiduelle (< 1 % de l'énergie) ;
- **les écarts maximaux** (jusqu'à ~30 dB) se concentrent dans des creux étroits de la réponse, audibles comme coloration même quand le RMS de bande est modeste ;
- **en extrême proche** ($r = 25$ cm, soit ~15 % du curseur depuis la V4.2 ; gain plafonné à +15 dB, filtre nettement plus énergique), il faut 256 échantillons pour repasser sous ~0,8 dB RMS en grave ; 192 en laissent encore ~2,5.

**Pourquoi le seuil tombe sous 128 à 32 kHz précisément.** Le seuil s'exprime en **durée** (≈ 6 ms pour le grave du modèle de proximité), pas en échantillons ; le nombre d'échantillons équivalent croît donc proportionnellement à la fréquence d'échantillonnage : ~192 à 32 kHz, ~265 à 44,1 kHz, ~288 à 48 kHz. Les valeurs communément citées de raccourcissement de HRIR (par exemple « 256 ou même 128 échantillons » dans le cours pyfar cité en §2.3) s'entendent à 44,1/48 kHz (2,9 à 5,8 ms) et pour la **localisation** de HRIR brutes : la localisation survit à la troncature parce que l'attaque porte l'ITD et les premières réflexions du pavillon, et elle est intacte par construction. Le **timbre**, lui, dépend de la queue, et la chaîne de l'émulateur y ajoute celle du filtre de proximité (~6 ms) : c'est pourquoi une écoute critique du timbre exige à 32 kHz au moins 256 échantillons par position, 128 étant un plancher de monitoring grossier, et le complet (557 pour un fichier de 256 à 44,1 kHz) restant la référence pour l'export de test.


**Niveau à une fréquence donnée vs RMS de bande : les deux mesures sont compatibles (clarification).** Le tableau ci-dessus agrège l'écart de réponse sur toute la bande 0,1–0,5 kHz, écarts max compris (concentrés dans des creux étroits entre modes) : il ne dit pas que le **niveau à une fréquence donnée** chute d'autant. Si l'on sonde une seule fréquence $f$ (sinusoïde de test, barre du bargraph), les seuils se calculent directement : l'effondrement arrive quand le lobe à −6 dB de la fenêtre traverse $f$, soit $p \approx f_s/(2f)$ — à 300 Hz et 32 kHz : **$p \approx 53$ échantillons** ; la stabilisation arrive à une ou deux périodes, $p \approx f_s/f$ à $2f_s/f$ — soit **107 à 213 échantillons** à 300 Hz. Entre 128 et 192, l'écart à 300 Hz reste ≤ 1 dB (inaudible, la normalisation d'énergie de l'étape 5 écrasant encore ce reste) alors même que le RMS de bande du cas riche en grave vaut plusieurs dB. Une mesure à 300 Hz — courbe stable à partir d'une centaine de coefficients, chute marquée vers 50–60 (≈ 6 dB), rien d'audible entre 128 et 192 — est donc cohérente point par point avec les mécanismes (a) et (b) ci-dessus, sans contradiction avec le tableau. Deux rappels d'interprétation : la falaise à ~192 échantillons est un critère de **timbre** attaché à la queue du filtre de proximité en correction forte (et au cas synthétique délibérément riche en grave tardif) — au point neutre (100 %), le filtre étant inactif, cette queue n'existe pas dans le noyau et la falaise ne s'applique pas ; et la normalisation de l'étape 5 « rend » l'énergie grave coupée au profit relatif du médium-aigu : le déplacement est un timbre, pas un niveau. En pratique : une période ($p \approx f_s/f$) suffit pour un critère de niveau à $f$ ; 192–256 restent la marge de timbre pour la correction de proximité.

---

## 3. Implémentation JavaScript / Web Audio (celle de l'émulateur)

### 3.1 Architecture

Depuis la V4.6, l'émulateur ne délègue plus la convolution temps réel au `ConvolverNode` du Web Audio : la lecture passe par un **moteur de convolution FIR maison** (AudioWorklet `noyau-fir`) qui réplique exactement l'architecture visée en DSP/FPGA — convolution directe par blocs de 128 échantillons, **banc de coefficients actif** (celui que le FIR lit) et **banc cible** (chargé coefficient par coefficient, hors du chemin audio), historique d'entrée jamais réinitialisé. Le `ConvolverNode` ([spécification W3C](https://www.w3.org/TR/webaudio/)) reste utilisé pour l'export WAV hors ligne et sert de **repli automatique** si l'AudioWorklet est indisponible (contexte non sécurisé, vieux navigateur) :

```text
BufferSource (WAV, boucle)
      │
AudioWorklet noyau-fir (FIR directe : banc actif ← banc cible, fondu par blocs de 128)
      │   └─ repli si AudioWorklet indisponible : ConvolverNode (bascule directe)
GainNode (gain utilisateur + gain du mixage)
      │
   mixage maître ──► sortie stéréo
```

Points clés de l'implémentation :

- **chaîne unique `traiterHRIR`** : les étapes 2 à 7 du §2.3 (prétraitement, rééchantillonnage, troncature, normalisation, gain, quantification) sont réalisées par une seule fonction, appelée à l'identique par la **lecture audio** (`hrirBuffer`), l'**export WAV** et l'**export CSV** — les trois sorties sont donc garanties cohérentes entre elles ; l'étape 1 (acquisition/interpolation) est assurée par `getHRIR` ;

- **un moteur FIR par source** (A, B, C) : un nœud `AudioWorkletNode` mono en entrée, stéréo en sortie ; les nouveaux coefficients partent par `port.postMessage` (transfert sans copie des deux bancs) ; en repli, un `ConvolverNode` par source, noyau stéréo installé via `conv.buffer = buf` ;
- **`normalize=false`** : la normalisation d'énergie est faite à la main à l'étape 5 du §2.3, pour préserver l'ILD entre oreilles ;
- **gain maître à l'unité (V4.3)** : plus de marge de saturation artificielle (l'ancien facteur 0,5 / −6 dB est supprimé, en lecture comme à l'export WAV) ; le niveau est porté par la normalisation à énergie 2 de l'étape 5 : une source au centre sort au même niveau que le fichier joué direct ;
- **bypass de spatialisation (V4.3)** : la case de l'étape 1 remplace les noyaux par un Dirac stéréo ($y_L = y_R = x$), sans reconstruire le graphe — les trois sources restent mixées avec leurs gains ; l'export CSV est désactivé dans ce mode ; l'égalisation en champ diffus (V4.4, case 2a) s'applique automatiquement de façon identique à la lecture, à l'export WAV et à l'export CSV (mention dans l'en-tête), et n'a aucun effet dans ce bypass (le Dirac identité n'est pas convolué) ;
- **remplacement à chaud** : `applyHRIR()` envoie la nouvelle cible pendant la lecture (rotation, distance, rééchantillonnage, précision) : le banc cible est rempli **coefficient par coefficient sans interrompre le rendu** — plus aucune réécriture du type `conv.buffer`, dont la reconstruction interne de l'état du ConvolverNode à chaque affectation était la cause des craquements documentés dans `Craquements.md` (le fondu par paliers de la V4.5 restait audible car chacun de ses paliers réinitialisait l'état : neuf affectations par transition au lieu d'une) ;
- **moteur FIR maison et fondu par blocs (V4.6)** : à chaque bloc de rendu (128 échantillons), le banc actif avance vers le banc cible : $h \leftarrow h + (h_\text{cible} - h)/r$, le compteur $r$ décrémentant de $P = 32$ à 1 — convergence **exacte en 32 blocs ≈ 85 ms** à 48 kHz, terminée avant le pas de rotation de 100 ms ; le premier pas ne porte que 1/32 du saut total (contre le saut entier d'une bascule de `conv.buffer`) ; la convolution étant **linéaire en $h$** et l'historique d'entrée étant conservé (le moteur appartient à l'application), ce fondu de coefficients est un **véritable fondu croisé de signaux**, mathématiquement continu — la correction exacte du défaut de la V4.5, dont le fondu était juste mais dont le support (réaffectation du tampon du ConvolverNode) détruisait l'état à chaque palier ; les coefficients intermédiaires sont quantifiés sur la grille float16 du sélecteur de précision (miroir de la BRAM de la cible matérielle) ; une nouvelle cible arrivant en cours de transition reprend **de l'état courant du banc actif** ; premier noyau, changement de longueur ou case décochée : installation directe ; `stop()` envoie un message d'arrêt qui libère les bancs et l'historique ; les exports WAV/CSV, rendus hors ligne sur les coefficients cibles finaux, ne changent pas (golden model du CSV préservé) ; la case décochée réalise la **bascule directe de la banque au bloc suivant** — exactement le comportement du FPGA actuel, et elle est elle aussi propre : l'historique d'entrée étant conservé par le moteur maison, aucun clic ne peut apparaître (les craquements historiques venaient de la reconstruction du `ConvolverNode` à chaque affectation de `conv.buffer`, pas du saut de coefficients) ; la comparaison à l'écoute est donc : case cochée = morph de 32 blocs ≈ 85 ms, case décochée = saut de timbre net, audible surtout sur les grands déplacements (source déplacée à l'opposé, changement de distance) ; depuis la V4.7, le processeur est **réenregistré à chaque contexte audio recréé** (le sélecteur de fréquence d'échantillonnage recrée le contexte : l'ancienne promesse d'enregistrement, périmée, laissait la lecture morte après un changement de fréquence en lecture) ; depuis la V4.10, un module refusé en URL blob: (page locale file:// : le chargeur de worklet de Edge/Chromium refuse l'origine nulle blob:null/…, pas Firefox) est **rechargé en URL data:** portant exactement le même code, et l'indicateur du module 4 précise le genre d'URL chargé et le motif d'un éventuel repli ;
- **export WAV** : le même graphe est reconstruit dans un `OfflineAudioContext` (rendu plus rapide que temps réel, déterministe) avec le `ConvolverNode` de repli sur les **coefficients cibles finaux** — exactement l'état où le moteur maison converge, les deux moteurs sont donc garantis cohérents ;
- **analyse spectrale temps réel (module 4)** : un `AnalyserNode` (FFT 4096, lissage 75 %) est branché après le mixage maître (`master → analyseur → destination`) et alimente un bargraph de 64 barres logarithmiques (30 Hz à 16 kHz, −80 à 0 dB) avec capuchons de maximum glissant sur 3 s (maintien puis chute à 20 dB/s) ; il est transparent pour le son et absent du graphe d'export WAV/CSV ;
- **prétraitement à phase nulle par FFT** : depuis la V4.0, le prétraitement (`pretraiterProximite`, complété par l'égalisation en champ diffus `calculerEqDiffus` en V4.4) compose les modules dans une FFT unique $O(M \log M)$ en `Float64Array`, une fois par changement de position (pas de contrainte temps réel).

### 3.2 Spécificités numériques

Le Web Audio travaille en **float32** : l'émulateur écrit les coefficients en `Float32Array` (`copyToChannel`) et, pour le test d'écoute float16, applique la quantification aller-retour IEEE-754 demi-précision en **dernière étape** (étape 7 du §2.3), juste avant l'installation : le CSV hexadécimal exporté correspond exactement au signal joué. Depuis la V4.6, le moteur maison accumule en double précision (float64) et rend en float32, et les coefficients de son banc actif vivent sur la grille float16 du sélecteur lorsqu'il est actif — le moteur Web est ainsi un **simulateur bit à bit de la BRAM de coefficients** de la cible DSP/FPGA.

---

## 4. Implémentation DSP / FPGA

Pour un produit embarqué (casque actif, barre spatiale, FPGA audio), la même chaîne se réalise soit en **logiciel DSP**, soit en **matériel FPGA**. Le budget de calcul est identique au §2.2 (≈ 221 MMAC/s pour 3 sources), très confortable pour les composants modernes.

**Exemple de dimensionnement — 32 kHz, 192 coefficients, float16.** Configuration type d'un produit embarqué : $f_s = 32$ kHz, troncature à $p = 192$ coefficients par canal (noyau de 6 ms), coefficients float16 (étape 7). Déroulé pour un HRIR SOFA de 256 échantillons à 44,1 kHz : étape 2 → 767 échantillons (queue du filtre de proximité), étape 3 → 557 à 32 kHz (sinc fenêtré), étape 4 → 192 (fondu de sortie $F = 16$), étapes 5-6-7 → normalisation, gain $1/r$, float16. Budget :

- **charge** : $192 \times 32\,000 = 6{,}1$ MMAC/s par canal → $12{,}3$ MMAC/s par source stéréo → **36,9 MMAC/s pour les 3 sources** (six fois moins que la configuration pleine du §2.2) ;
- **stockage** : $192 \times 2 \times 3 = 1\,152$ coefficients × 2 octets (float16) = **2 304 octets, soit exactement un bloc BRAM de 18 kb** pour l'ensemble des noyaux ;
- **précision** : float16 = 5 bits d'exposant + 10 de mantisse, précision relative $2^{-11} \approx 4{,}9\cdot10^{-4}$ (pire cas −66 dB) ; équivalent fixe : Q1.15 avec accumulation 48 bits ;
- **temps** : période d'échantillon 31,25 µs ; 1 152 MAC par période pour tout le mixage → une seule tranche DSP à 50 MHz (1 152 cycles = 23 µs) couvre la charge ; bloc d'interruption de 64 échantillons = 2 ms de latence tampon.

### 4.1 DSP logiciel (SHARC, TI C6000, Cortex-M7/A avec CMSIS-DSP)

Architecture type par blocs (traitement par interruption audio de 64–128 échantillons) :

```text
I2S / TDM ──► DMA ──► tampon circulaire x[n]
                             │
              ┌──────────────┴──────────────┐
              │   FIR stéréo par source     │
              │   y = Σ b_k · x[n−k]        │
              └──────────────┬──────────────┘
                             │
              double tampon des noyaux (ping-pong)
                             │
                    mixage + sortie I2S
```

- **FIR direct** pour de courts noyaux : filtres FIR de CMSIS-DSP (`arm_fir_f32`), SIMD 32 bits, un canal par instance ; le noyau stéréo 767 taps × 6 canaux ≈ 221 MMAC/s reste faible pour un Cortex-M7 à 600 MHz avec MAC SIMD double ; en configuration 32 kHz / 192 coefs (§4), les 36,9 MMAC/s des 6 canaux occupent ~6 % d'un cœur à 600 MHz (1 MAC/cycle) ;
- **convolution partitionnée** pour économiser l'énergie : FFT réelle (`arm_rfft_fast_f32`) de taille 1024–2048, overlap-add uniforme ([Wefers, 2015](https://doi.org/10.20381/ruor-7651)) ; latence ajoutée = 1 bloc (ex. 512/48 000 = 10,7 ms) ;
- **changement de noyau sans clic** : le nouveau noyau est chargé **coefficient par coefficient dans une banque cible** pendant que le FIR continue de lire la banque active, qui converge ensuite vers la cible bloc par bloc (§4.4) — la bascule atomique ping-pong n'est plus nécessaire : le fondu met à jour la banque active in place entre deux blocs ;
- **arithmétique** : float32 (SHARC natif), ou virgule fixe Q31 avec accumulateur 64/80 bits (Blackfin, Cortex-M4) ; la quantification float16 de l'émulateur trouve son équivalent fixe dans le choix Q1.15/Q1.31 et l'arrondi au plus proche pair.

### 4.2 FPGA (Xilinx/AMD, Intel/Altera)

Deux stratégies, du plus simple au plus efficace :

**a) FIR parallèle systolique (latence minimale)**

Chaque tap est une cellule MAC (registre + multiplieur) chaînée ; le pipeline traite **un échantillon par cycle d'horloge** :

```text
x(n) ─►[z⁻¹]─►[z⁻¹]─► ... ─►[z⁻¹]──   (ligne à retard, BRAM ou registres)
        │       │              │
       ×b₀     ×b₁    ...      ×b₇₆₆    (DSP slices)
        │       │              │
        +───────+──── ... ──────+      (arbre additif) ──► y(n)
```

- charge d'horloge : à 48 kHz, un noyau de 767 taps réclame 767 × 48 000 ≈ **37 MMAC/s par canal**, soit ~74 MMAC/s stéréo : **une seule tranche DSP (ex. DSP48E2, 1 MAC/cycle à 400 MHz) suffit par canal**, les 6 canaux tenant dans 6 tranches, ou une tranche time-multiplexée à 450 MHz ; en configuration 32 kHz / 192 coefs, une seule tranche à 50 MHz suffit pour les 6 canaux (1 152 cycles = 23 µs < 31,25 µs de période) ;
- latence : quelques cycles (pipeline), aucun bloc : **convolution transparente** (zéro latence algorithmique) ;
- ressources type pour 3 sources stéréo : ~6 tranches DSP, quelques BRAM pour les noyaux (767 × 2 × 16 bits ≈ 3 ko/source ; 192 × 2 × 16 bits = 768 octets/source en configuration réduite), LUT modestes ;

**b) Convolution partitionnée par FFT (surface minimale)**

Une seule engine FFT (radix-2/radix-4, IP fournisseur), un multiplieur complexe et une RAM : le coût passe de $O(N)$ à $O(\log N)$ par échantillon au prix d'une latence d'un bloc et d'un contrôle plus complexe (overlap-add, twiddle, ordonnancement). Réservé aux grands noyaux (BRIR de salle, $N$ en milliers de taps).

**Points de conception FPGA communs :**

- **virgule fixe** : entrée I2S en Q1.31 (ou Q1.15), coefficients en Q1.15/Q1.31, accumulation 48 bits native DSP48, saturation + arrondi en sortie ; la dynamique est maîtrisée par la même normalisation d'énergie que l'émulateur (§2.3) ;
- **stockage des noyaux** : BRAM double port pour la banque active (lue par le FIR) et la banque cible (écrite par le chargeur, un mot par accès) ; le fondu V4.6 (§4.4) met à jour la banque active **in place** entre deux blocs — le double banc ping-pong de la banque active n'est plus nécessaire, seule la banque cible s'ajoute (~2,3 ko en configuration du §4) ;
- **flux audio** : I2S/TDM8 entrée, latence de mesure en échantillons (pas en blocs) pour la variante parallèle — précieuse pour le suivi de rotation en temps réel ;
- **ordre de bit exact** : si l'objectif est de répliquer l'émulateur bit à bit, la quantification float16 du CSV (étape 7, appliquée en dernier après fenêtrage et normalisation) doit être répliquée par le même arrondi IEEE-754 demi-précision avant conversion fixe — c'est le sens du CSV hexadécimal exporté : servir de vecteur de test (golden model) pour le DSP/FPGA.

### 4.4 Fondu des coefficients par bancs actif/cible (V4.6) : implémentation et surcoût

Le moteur Web V4.6 (§3.1) **est** l'implémentation embarquée : convolution FIR directe, banc actif lu par le FIR, banc cible chargé coefficient par coefficient, historique d'entrée jamais réinitialisé, fondu par blocs. Le portage DSP/FPGA n'est pas une adaptation mais une transcription — c'était le but : tester dans le navigateur exactement ce que la cible calculera.

**Protocole commun (DSP et FPGA), identique au processeur `noyau-fir` publié :**

1. à l'arrivée d'un nouveau noyau $h_\text{cible}$ (pas de rotation, changement de distance…), la banque cible est **chargée coefficient par coefficient** : un mot par accès mémoire, à n'importe quel rythme — le FIR continue de lire la banque active, le chemin audio n'est jamais touché ;
2. à chaque bloc audio (le quantum de rendu Web de 128 échantillons ; l'interruption DSP/FPGA de 64–128 échantillons joue le même rôle), la banque active avance d'un pas : $h \leftarrow h + (h_\text{cible} - h)/r$, le compteur $r$ décrémentant de $P$ à 1 — **1 soustraction + 1 MAC par coefficient et par bloc**, l'inverse $1/r$ venant d'une petite ROM de $P$ mots ; $P$ se règle à la cadence de mise à jour : 32 blocs ≈ 85 ms à 48 kHz ; à 32 kHz (bloc de 4 ms), prendre $P = 16$ (64 ms) pour rester sous un pas de rotation de 100 ms ;
3. au pas $r = 1$, la banque cible **exacte** est recopiée : convergence en exactement $P$ blocs, l'état final est identique au golden model du CSV (étape 7 inchangée) — le plus grand saut de la transition est le **premier** pas, $1/P$ du saut total (≈ −30 dB pour $P = 32$, contre le saut entier d'une bascule de `conv.buffer`) ;
4. nouvelle cible en cours de fondu : la banque cible est simplement réécrite, la convergence repart **de l'état courant de la banque active** (reprise exacte du module Web) ;
5. la convolution étant linéaire en $h$ et l'historique d'entrée étant conservé, le fondu de coefficients égale un **fondu croisé de signaux** : continuité mathématique, aucune réinitialisation d'état — le défaut du `ConvolverNode` (chaque affectation de `conv.buffer` reconstruit le moteur interne) ne peut pas se produire ici.

**DSP logiciel (§4.1, interruption de bloc existante).** Un pas de fondu des 6 canaux = $192 \times 6 = 1\,152$ (soustraction + MAC) par bloc de 128 échantillons ; à 250 blocs/s (32 kHz) : **≈ 288 kMAC/s, soit 0,8 % du budget de convolution (36,9 MMAC/s)** — imbriquable dans l'interruption sans déplacer un cycle du FIR, et **uniquement pendant les transitions** (aucun rafraîchissement en régime permanent). Mémoire : **une seule banque supplémentaire** (la cible) = $1\,152 \times 2$ octets = **2,3 ko en float16** (9,2 ko en float32) — la loi convergeant depuis la banque active elle-même, ni banque « précédent » ni delta ne sont nécessaires (c'est l'amélioration du schéma V4.5, qui en demandait deux).

**FPGA (§4.2a, moteur FIR à 50 MHz).** Un pas de fondu consomme 1 152 cycles par bloc de 4 ms : **moins de 0,3 % des cycles** — le séquenceur de fondu partage les creux du moteur FIR, **aucune tranche DSP supplémentaire** ; en variante prudente, un soustracteur-additionneur 16 bits et un multiplicateur 18 × 18 dédiés (une demi-tranche DSP48) font le fondu en autonomie. Mémoire : la banque cible (2,3 ko en configuration 32 kHz / 192 coefs) **tient dans le même bloc BRAM 18 kb que les banques actives** (2 304 octets) : **zéro BRAM supplémentaire** ; en configuration pleine ($N = 767$, 16 bits), 9,2 ko : **un demi-bloc BRAM 18 kb de plus**. Logique : compteur de blocs restants (5 bits pour $P = 32$), ROM des inverses $1/r$ (32 mots), séquenceur : **≈ 50–100 LUT/FF**, négligeable. L'ordre de bit exact du golden model CSV est préservé : le dernier pas recopie la banque cible exacte, et les coefficients intermédiaires vivent sur la même grille float16 — le moteur Web quantifie ses paliers exactement comme la BRAM le fera.

**Bilan du surcoût par rapport à la convolution seule :** < 1 % de charge MAC, et seulement pendant les transitions ; zéro BRAM (32 kHz / 192 coefs) à un demi-bloc 18 kb ($N = 767$) ; ≈ 50–100 LUT/FF ; zéro à une demi-tranche DSP. Comme la case du module Web, le fondu est **débrayable par source** : $r = 1$ (recopie directe de la banque cible au prochain bloc) restaure exactement le comportement sans fondu.

### 4.3 Ordre de grandeur comparatif

| | Convolveur Web Audio | DSP logiciel (Cortex-M7) | FPGA FIR parallèle |
|---|---|---|---|
| Arithmétique | float32 (FFT partitionnée) | float32 SIMD | fixe Q1.31, acc. 48 bits |
| Charge (3 src., N=767) | native navigateur | ~221 MMAC/s ≈ 40 % d'un cœur 600 MHz | 6 tranches DSP @ ~400 MHz |
| Latence de convolution | ~1 quantum (2,7 ms) + file | 1 bloc (0,3–10 ms) | quelques cycles (< 1 µs) |
| Changement de noyau | à chaud, fondu 32 blocs ≈ 85 ms (V4.6, §3.1) | banc cible + fondu par blocs (§4.4) | banc cible + fondu par blocs (§4.4) |
| Déterminisme | non (planification navigateur) | temps réel mou | strict (cycles fixes) |

---

## 5. Sources

- Wightman, F. L., & Kistler, D. J. (1989). *Headphone simulation of free-field listening. I: Stimulus synthesis.* JASA 85(2), 858–867. DOI 10.1121/1.397557 — [lien éditeur](https://pubs.aip.org/asa/jasa/article-abstract/85/2/858/807019/Headphone-simulation-of-free-field-listening-I?redirectedFrom=fulltext) (fondation de la synthèse par convolution HRIR ; partie II : *Psychophysical validation*, 868–878, DOI 10.1121/1.397558)
- Møller, H. (1992). *Fundamentals of binaural technology.* Applied Acoustics 36(3/4), 171–218. DOI 10.1016/0003-682X(92)90046-U — [ScienceDirect](https://www.sciencedirect.com/science/article/pii/0003682X9290046U), [PDF](https://vbn.aau.dk/files/54564101/Moller_1992.pdf)
- Blauert, J. *Spatial Hearing: The Psychophysics of Human Sound Localization.* MIT Press, 2ᵉ éd. 1997 (cadre psychoacoustique ILD/ITD/pavillon).
- Begault, D. R. (1994). *3-D Sound for Virtual Reality and Audio Productions.* AES / Morgan Kaufmann (synthèse binaurale appliquée, conventions sphériques).
- AES69-2015 (rév. 2020). *AES standard for file exchange: Spatial acoustic data file format (SOFA)* — [AES](https://aes2.org/publications/standards/) (format lu par l'émulateur).
- W3C. *Web Audio API* — [spec](https://www.w3.org/TR/webaudio/) (`ConvolverNode`, `OfflineAudioContext`).
- Wefers, F. (2015). *Partitioned Convolution Algorithms for Real-Time Auralization.* Logos Verlag. DOI 10.20381/ruor-7651 (convolution partitionnée : overlap-add/save, latence/charge).
- Møller, H., Sørensen, M. F., Hammershøi, D., & Jensen, C. B. (1995). *Transfer characteristics of headphones measured on human ears.* JASA 98(1) ; et Møller et al. (1996), *Binaural technique: Do we need individual recordings?* JAES 44(4/5) (individualisation, restitution casque).
- Complément du dépôt : [modele_parametrique_de_proximite.md](modele_parametrique_de_proximite.md) (modèle de proximité, Duda & Martens 1998, Brungart 1999).
- pyfar — Open Educational Resources, TU Berlin. *HRTF processing* (traitement des HRTF : fenêtrage, raccourcissement des HRIR à 256/128 échantillons) — [pyfar-oer.readthedocs.io](https://pyfar-oer.readthedocs.io/en/latest/oer/courses/Virtual_Acoustic_Reality_TUB/hrtf_processing/hrtf_processing.html) (fondement de l'étape 4 : la queue d'une HRIR peut être tronquée sans perte audible).

---

*L'émulateur applique ce traitement dans `SOFA_Emulator.html` (fonctions `getHRIR`/étape 1 puis `traiterHRIR`/étapes 2–7, `hrirBuffer`, `startGraph`, `applyHRIR`, `installerNoyau` et le processeur `noyau-fir`), chaque ligne de script commentée en français. La chaîne en 7 étapes est partagée par la lecture, l'export WAV et l'export CSV. Le CSV hexadécimal exporté (float32/float16, longueur tronquée ou complète) constitue un vecteur de test « golden model » pour toute réalisation DSP/FPGA — le moteur de lecture V4.6 étant déjà la transcription exacte de la cible. Depuis la V4.11, l'export propose au choix les positions mesurées du fichier ou une grille interpolée aux pas d'azimut et d'élévation réglables (1° à 45°, anneaux d'élévation dans l'étendue du fichier, densité d'azimuts comprimée en cos(élévation) vers les pôles — moins de points au zénith, comme les grilles de mesure) ; chaque position interpolée passe par la même interpolation 3 points que la lecture puis par la chaîne complète des 7 étapes, le golden model est donc préservé dans les deux modes.*

