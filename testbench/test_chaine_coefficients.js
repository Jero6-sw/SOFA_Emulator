"use strict";
/* Non-régression de la chaîne des 7 étapes (V4.3 → V4.5), exécutée sur le script PUBLIÉ de ../SOFA_Emulator.html. */
/* Références théoriques : énergie 2 à 100 % (normalisation V4.3), gain 1/r de l'étape 6 multipliant l'énergie par (R0/r)², */
/* plafond +15 dB (borne du modèle de proximité), longueurs N + L_PROX − 1 et sa version rééchantillonnée, point neutre V4.2, */
/* égalisation en champ diffus neutre (module unitaire = décochée), troncature à énergie constante, quantification float16 de l'étape 7. */

const E=(typeof require==="function"&&typeof module!=="undefined")?require("./extraire_script.js"):globalThis.__EXTRAIRE__; // chargement de la bibliothèque d'extraction (Node ou bac à sable)

function run(){ // exécute tous les cas de test et renvoie le rapport
  const cas=[]; // liste des vérifications
  const verif=(nom,attendu,obtenu,tol)=>{ // enregistre une vérification : nom, attendu, obtenu, tolérance absolue
    const ok = tol===undefined ? attendu===obtenu : Math.abs(obtenu-attendu)<=tol; // égalité stricte ou tolérance
    cas.push({nom, attendu, obtenu, ok}); // mémorisation du résultat
    return ok; // verdict
  };
  const VM=E.vmChaine(); // machine virtuelle de la chaîne avec ses stubs ($ et sofa)
  const {api, sofa, set, setSofa}=VM; // API compilée, fichier factice et pilotage des cases
  const energie=t=>{ let e=0; for(let i=0;i<t.L.length;i++) e+=t.L[i]*t.L[i]+t.R[i]*t.R[i]; return e; }; // énergie totale gauche + droite du noyau final
  const N0=256; // longueur du HRIR synthétique : la même que la configuration de référence de la documentation
  const Lb=new Float64Array(N0), Rb=new Float64Array(N0); // canaux bruts du HRIR factice
  Lb[62]=1; Rb[31]=1; // impulsion directe retardée : oreille droite à n=31, oreille gauche à n=62 (source à 90°, ITD brut ≈ 0,70 ms)
  const canaux=()=>[Float64Array.from(Lb), Float64Array.from(Rb)]; // copies fraîches à chaque appel (la chaîne modifie ses tampons en place)
  setSofa({N:N0, sr:44100, M:1, R:2, earSwap:false, hrir:new Float64Array(2*N0)}); // fichier SOFA factice : 1 position, 2 oreilles, 256 échantillons à 44,1 kHz
  // ---- A. énergies de sortie aux distances de référence (égalisation décochée : timbre natif) ----
  for(const [d, ref] of [["100",2.0],["50",8.0],["25",32.0],["1",63.2]]){ // pour chaque distance : 100 % neutre, 50 % deux fois plus près, 25 % quatre fois, 1 % plafond
    set({dist:d, eqOn:false, gdistOn:true, npts:"0", prec:"32"}); // configuration de la campagne
    const t=api.traiterHRIR(...canaux(),90,0,44100); // chaîne complète des étapes 2 à 7 à 44,1 kHz
    verif("énergie du noyau à "+d+" % de la distance de mesure", ref, energie(t), 0.05*ref+0.02); // théorie : énergie 2 × (R0/r)², plafonnée à 2 × 10^(15/10) ≈ 63,2 à 1 %
  }
  set({dist:"100", eqOn:false, gdistOn:false, npts:"0", prec:"32"}); // gain 1/r neutralisé par la case de l'étape 6
  verif("énergie à 100 % avec gain 1/r neutralisé", 2.0, energie(api.traiterHRIR(...canaux(),90,0,44100)), 0.02); // la neutralisation ramène l'énergie à la cible de l'étape 5
  // ---- B. troncature : énergie constante quel que soit le paramètre de l'étape 4 ----
  set({dist:"100", eqOn:false, gdistOn:true, npts:"128", prec:"32"}); // troncature à 128 échantillons (fondu de sortie en demi-cosinus)
  const tTronc=api.traiterHRIR(...canaux(),90,0,44100); // chaîne avec l'étape 4 active
  verif("longueur du noyau tronqué à 128 échantillons", 128, tTronc.N); // la troncature s'applique à la longueur demandée exactement
  verif("énergie du noyau tronqué (constante quel que soit le paramètre)", 2.0, energie(tTronc), 0.02); // la normalisation de l'étape 5 est recalculée sur la longueur finale
  // ---- C. longueurs de la chaîne avec et sans rééchantillonnage ----
  set({dist:"100", eqOn:false, gdistOn:true, npts:"0", prec:"32"}); // configuration complète par défaut
  const t441=api.traiterHRIR(...canaux(),90,0,44100); // sans rééchantillonnage (fréquence du fichier conservée)
  const t320=api.traiterHRIR(...canaux(),90,0,32000); // avec décimation vers 32 kHz (sinc fenêtré de l'étape 3)
  verif("longueur à 44,1 kHz : N + L_PROX − 1 = 767", 767, t441.N); // 256 échantillons + queue du filtre de proximité de 511 échantillons
  verif("longueur à 32 kHz : 767 × 32/44,1 arrondi = 557", 557, t320.N); // rééchantillonnage en bloc de la longueur prétraitée
  // ---- D. point neutre V4.2 : décocher le gain 1/r à 100 % ne change rien ----
  set({dist:"100", eqOn:false, gdistOn:true, npts:"0", prec:"32"}); // gain actif à la distance de mesure
  const refOn=api.traiterHRIR(...canaux(),90,0,44100); // noyau de référence avec l'étape 6 active
  set({dist:"100", eqOn:false, gdistOn:false, npts:"0", prec:"32"}); // gain neutralisé
  const refOff=api.traiterHRIR(...canaux(),90,0,44100); // noyau avec l'étape 6 neutralisée
  let ecartNeutre=0; // écart maximal entre les deux noyaux, échantillon par échantillon
  for(let i=0;i<refOn.N;i++) ecartNeutre=Math.max(ecartNeutre, Math.abs(refOn.L[i]-refOff.L[i]), Math.abs(refOn.R[i]-refOff.R[i])); // comparaison exhaustive des deux canaux
  verif("point neutre : gain 1/r nul à 100 % (écart max bit à bit)", 0, ecartNeutre); // à R0, le gain vaut exactement 1 et les corrections sont nulles : noyaux identiques
  // ---- E. égalisation en champ diffus neutre : module unitaire coché = décoché ----
  set({dist:"100", eqOn:false, gdistOn:true, npts:"0", prec:"32"}); // référence avec la case 2a décochée
  const refSansEq=api.traiterHRIR(...canaux(),90,0,44100); // noyau sans égalisation
  sofa.eqL=new Float64Array(1025).fill(1); sofa.eqR=new Float64Array(1025).fill(1); sofa.eqM=2048; // égalisation factice de module 1 partout (taille FFT du prétraitement pour N=256)
  set({dist:"100", eqOn:true, gdistOn:true, npts:"0", prec:"32"}); // case 2a cochée avec un module unitaire
  const refAvecEq=api.traiterHRIR(...canaux(),90,0,44100); // noyau avec l'égalisation « active » mais neutre
  let ecartEq=0; // écart maximal entre les deux noyaux
  for(let i=0;i<refSansEq.N;i++) ecartEq=Math.max(ecartEq, Math.abs(refSansEq.L[i]-refAvecEq.L[i]), Math.abs(refSansEq.R[i]-refAvecEq.R[i])); // comparaison exhaustive
  verif("égalisation de module unitaire = égalisation décochée (écart max)", 0, ecartEq); // un module de 1 partout ne doit rien changer, même composé dans la même FFT
  // ---- F. quantification float16 de l'étape 7 : la normalisation tient malgré la grille demi-précision ----
  set({dist:"100", eqOn:false, gdistOn:true, npts:"0", prec:"16"}); // sélecteur de codage sur float16 (dernière étape de la chaîne)
  const t16=api.traiterHRIR(...canaux(),90,0,44100); // chaîne complète avec l'étape 7 active
  verif("énergie du noyau quantifié float16", 2.0, energie(t16), 0.01); // la grille demi-précision (précision relative 2^-11) décale l'énergie de moins de 0,5 %
  const passes=cas.filter(c=>c.ok).length; // nombre de vérifications réussies
  return { test:"Non-régression chaîne des 7 étapes (V4.3 → V4.5)", passes, echecs:cas.length-passes, cas }; // rapport complet
}

if (typeof module!=="undefined" && module.exports) module.exports={run}; // export Node.js

/* Exécution en ligne de commande : node test_chaine_coefficients.js */
if (typeof require==="function" && require.main===module){ // si lancé directement
  const r=run(); // exécution des tests
  const fs=require("fs"); // accès fichiers
  fs.writeFileSync("results/resultats_chaine_coefficients.json", JSON.stringify(r,null,2)); // sauvegarde du rapport
  console.log(r.passes+" réussites / "+r.echecs+" échecs"); // résumé console
}
