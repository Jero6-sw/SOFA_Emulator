# Miroir des coefficients HRIR : R(+theta) = L(-theta)

Ce document quantifie, sur les donnees reelles de l'export complet de l'emulateur (v4.11), l'impact auditif de l'utilisation des memes coefficients en miroir gauche/droite, et valide la relation retenue pour le FPGA : **R(+theta) = L(-theta)** (et symetriquement **L(+theta) = R(-theta)**). En clair : la HRIR de l'oreille droite pour une source situee a +10 deg (cote gauche, convention SOFA antihoraire) est utilisee comme HRIR de l'oreille gauche pour la source miroir a -10 deg (cote droit), et reciproquement. L'enjeu : diviser par deux le nombre de coefficients stockes dans le FPGA, qui dispose d'un budget limite de 24 x 3 jeux, soit 72 vecteurs de 128 coefficients.

## 1. La relation de miroir et sa fausse jumelle

Deux relations de symetrie sont candidates quand on veut deduire la moite d'un cercle d'azimuts a partir de l'autre :

1. **Symetrie par le plan median sagittal** (relation retenue) : `R(+theta) = L(-theta)`. La source miroir est de l'autre cote de l'axe nez-nuque, dans le meme hemisphere avant ou arriere. Exemple correct : 10 deg a gauche cote oreille gauche equivaut a 10 deg a droite cote oreille droite.
2. **Symetrie antipodale** (a ne pas utiliser) : `L(+theta) = R(theta + 180)`, telle que "coef azimut 10 deg Left = coef azimut -170 deg Right". Cette relation traverse la tete d'avant en arriere : la position antipodale est dans l'hemisphere spectral oppose, la ou les HRIR n'ont rien en commun (c'est precisement le probleme avant/arriere de la localisation). Les mesures de la section 3 montrent qu'elle echoue sur tous les indices.

L'anneau de coefficients du `pkg_coeffs.vhd` actuel exploite deja implicitement la bonne relation : la moitie d'azimuts est stockee avec les deux oreilles, et pour une source situee dans l'autre moitie, le materiel lit les memes vecteurs en echangeant les index des deux oreilles (`az_l` / `az_r`). L'analyse qui suit valide ce choix a posteriori et en chiffre le cout.

## 2. Donnees et methode

- **Donnees** : export CSV complet de l'emulateur v4.11 : 826 positions interpolees (pas 5 deg azimut / 10 deg elevation, densite azimutale comprimee en cos(elevation) vers les poles), base HUTUBS pp1 (440 positions mesurees sur un sujet reel), egalisation en champ diffus active, distance de rendu 25 % (modele de proximite parametrique, gain 1/r neutralise), 2 canaux x 128 echantillons a 32 kHz. Ces HRIR sont exactement celles que le FPGA jouera.
- **Propriete prealable** : la grille interpolee est parfaitement symetrique ; les 342 paires miroirs de la zone utile (elevations -40 a +80 deg) existent au degre pres (ecart angulaire 0). L'ecart mesure ci-dessous est donc uniquement du a l'asymetrie anatomique du sujet (pavillons, torse), pas a un artefact de grille.
- **Protocole** : pour chaque paire, la paire binaurale reelle a la position miroir (360 - theta) est comparee a la prediction par miroir, c'est-a-dire la paire de la position (theta) les oreilles echangees. La relation antipodale est testee de la meme facon (position theta + 180).
- **Metriques** :
  - erreur ITD (delai interaural) par intercorrelation des deux canaux avec raffinage parabolique sous-echantillon, convention + = oreille droite en retard ; 1 echantillon = 31,25 microsecondes a 32 kHz ;
  - erreur ILD (difference de niveau interaurale) : `10 log10(E_G / E_D)`, difference entre paire reelle et paire predite ;
  - retard d'arrivee par seuil a 15 % du maximum de la HRIR (version "transitoire" de l'ITD) ;
  - coloration spectrale par bande : difference d'energie en dB entre paire reelle et paire predite, bandes 0,1-0,5 kHz, 0,5-2 kHz, 2-8 kHz, 8-16 kHz (DFT sur 128 points) ;
  - erreur RMS de forme d'onde : racine de l'energie de la difference, en % de l'energie du vecteur reel ; c'est une metrique severe (les HRIR se decorrelent vite), a lire relativement aux references de la section 3.

## 3. Resultats chiffres

Comparaison des deux relations sur les 342 paires (moyenne / 95e percentile / maximum) :

| Metrique | Miroir plan median `R(+theta)=L(-theta)` | Antipodale `L(+theta)=R(theta+180)` |
|---|---|---|
| Erreur ITD | 16 / 30 / 89 microsecondes | 29 / 67 / 119 microsecondes |
| Erreur ILD | 0,7 / 1,9 / 2,7 dB | 1,9 / 3,9 / 5,1 dB |
| Coloration 0,1-0,5 kHz | 0,26 / 0,64 / 1,0 dB | 2,1 / 4,2 / 4,7 dB |
| Coloration 0,5-2 kHz | 0,24 / 0,61 / 0,95 dB | 1,9 / 3,9 / 4,9 dB |
| Coloration 2-8 kHz | 0,10 / 0,25 / 0,45 dB | 0,9 / 1,7 / 1,9 dB |
| Coloration 8-16 kHz | 2,4 / 7,6 / 18 dB | 3,3 / 9,9 / 15 dB |
| Retard d'arrivee (mediane / p95) | 62,5 / 94 microsecondes | 62,5 / 156 microsecondes |
| Erreur RMS forme d'onde (moyenne) | 86 % (correlation 0,63) | 93 % |

Le miroir plan median domine sur tous les indices ; l'antipodale echoue partout, y compris dans les graves et les mediums (environ 2 dB de desequilibre), parce qu'elle echange les caracteristiques spectrales avant/arriere.

**References de decorrelation naturelle** (oreille homologue, meme elevation), pour relativiser l'erreur RMS :

| Ecart angulaire | Erreur RMS (mediane) | Correlation |
|---|---|---|
| 5 deg (pas de la grille CSV) | 27 % | 0,96 |
| 15 deg (pas de la table FPGA) | 71 % | 0,74 |
| 30 deg | 114 % | 0,33 |
| mauvaise oreille (erreur franche) | 105 % | - |

L'erreur du miroir (86 % en moyenne) est donc du meme ordre que la quantification angulaire a 15 deg deja acceptee par la table ; c'est une erreur fine, pas une erreur franche.

**Par zone et par elevation** (miroir plan median) :

- azimut : frontal 0-60 deg : 78 % RMS moyen ; lateral 60-120 deg : 112 % (pire zone, l'oreille ipsilaterale domine et son pavillon est le plus expose) ; arriere 120-180 deg : 68 % ;
- elevation : l'erreur croit du pole vers l'horizon puis decroit : 29 % a +80 deg, environ 91-97 % entre 0 et +40 deg, 68 % a -40 deg ;
- **axe median** (source a 0 deg ou 180 deg, ou le miroir impose G = D) : les deux oreilles mesurees different de 16 % RMS a l'avant (ILD maximal 0,43 dB) et de 35 % a l'arriere (ILD maximal 0,94 dB). C'est la tolerance qui justifie les vecteurs partages `C_LR_COEF_0` et `C_LR_COEF_180`.

## 4. Implications auditives

1. **Localisation laterale (gauche/droite) : preservee.** Les deux indices dominants de lateralisation restent intacts : erreur ITD de 30 microsecondes au 95e percentile (moins d'un echantillon a 32 kHz, sous le seuil de perception usuel de 40 a 60 microsecondes pour un stimulus large bande), erreur ILD de 1,9 dB au pire percentile. Ces erreurs sont de plus non biaisees : elles ne deplacent pas l'image sonore d'un cote ni de l'autre, elles l'empochent legerement.
2. **Aucune confusion avant/arriere supplementaire.** Le miroir plan median preserve l'hemisphere spectral : la position miroir (-theta) est dans le meme hemisphere, avant ou arriere, que la position d'origine (theta). Les indices monauraux qui discriminent l'avant de l'arriere (renforcement des graves frontaux, ombre de la tete, rides spectrales du pavillon) restent presents et coherents sur les deux canaux. La relation antipodale, elle, detruit ces indices : 2 dB de desequilibre jusqu'a 2 kHz, soit un risque reel de confusion avant/arriere.
3. **Timbre : inaudible sous 8 kHz, coloration variable au-dessus.** La coloration moyenne du miroir reste sous 0,26 dB (maximum 1 dB) sur toutes les bandes de 0,1 a 8 kHz : largement sous tout seuil de perception. Au-dela de 8 kHz, l'asymetrie des pavillons du sujet atteint 2,4 dB en moyenne et 7,6 dB au 95e percentile (jusqu'a 18 dB ponctuellement) : le timbre varie legerement selon que la source est dans la moitie stockee ou la moitie miroir, surtout en zone laterale, et les indices d'elevation portees par les rides spectrales haute frequence sont un peu plus flous. Levee de doute possible en ecoute A/B sur bruit filtre passe-haut 8 kHz ; en ecoute musicale normale, l'effet est du meme ordre que la difference entre deux ecoutes d'une meme position.
4. **Retards d'arrivee.** La mediane (2 echantillons, 62,5 microsecondes) est coherente avec l'erreur ITD : imperceptible isolement, sans effet sur l'externalisation ni sur la distance apparente.
5. **Synthese perceptive.** L'image sonore reste au bon endroit : pas de glissement lateral, pas d'inversion avant/arriere, pas d'effondrement de l'externalisation. Le cout reel du miroir est une legere variabilite du timbre au-dessus de 8 kHz, dependante de la position, maximale en zone laterale, invisible vers les poles hauts.

## 5. Consequences pour le FPGA

- **Gain de stockage** : avec le miroir, 72 vecteurs de 128 coefficients (144 kbit, 18 Kio, environ 4 blocs BRAM36) couvrent 24 azimuts x 3 anneaux d'elevation, les deux oreilles comprises. Sans miroir, la meme couverture demanderait 144 vecteurs (288 kbit, 36 Kio).
- **Coherence des erreurs** : l'erreur de miroir (86 % RMS) est du meme ordre que l'erreur de quantification angulaire du pas de 15 deg (71 % entre deux positions voisines). Autrement dit, dans ce budget, le miroir ne degrade pas la qualite de facon marquee par rapport a la discretisation deja acceptee ; affiner le pas azimutal sans miroir ameliorerait moins les choses que ce que le budget couterait.
- **Recommandation** : conserver le miroir. Si une ecoute critique fait remonter une difference de timbre cote miroir (audible surtout sur des transitoires riches en haute frequence, source laterale), les options de correction sont, par ordre de cout : stocker les deux moities pour l'anneau median uniquement (24 vecteurs de plus), ou passer a une base multi-sujets moyennee, naturellement plus symetrique.

## 6. Limites de l'analyse

- **Sujet unique** : HUTUBS pp1 est un sujet reel ; aucun etre humain n'est parfaitement symetrique, et l'erreur mesuree est l'asymetrie de ce sujet precis. Une tete artificielle symetrique ou une moyenne multi-sujets reduirait nettement l'ecart haute frequence.
- **Chaine de traitement symetrique** : l'egalisation en champ diffus, le modele de proximite et le reechantillonnage appliquent le meme filtre aux deux oreilles ; ils ne creent ni ne corrigent d'asymetrie. Seule l'anatomie du sujet est en cause dans les chiffres ci-dessus.
- **Seuils de perception** : les ordres de grandeur cites (JND d'ITD, d'ILD, de coloration) varient avec le signal et l'auditeur ; ils sont donnes pour des stimuli large bande et une ecoute au casque.
- **Metriques** : les mesures portent sur les HRIR egalisees et tronquees a 128 echantillons, c'est-a-dire exactement le signal que le FPGA produit ; les erreurs ITD sont mesurees avec une resolution d'un echantillon raffinee par interpolation parabolique.
