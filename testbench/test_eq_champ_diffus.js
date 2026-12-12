"use strict";
/* Campagne dédiée à l'égalisation en champ diffus (étape 2a, V4.4), sur le script PUBLIÉ de ../SOFA_Emulator.html. */
/* Invariant fondamental : eqL[k] · D(k) = 1 bin à bin, où D est la moyenne énergétique des modules sur les M positions, */
/* par oreille, avec le mapping earSwap (récepteur 1 = droite dans les fichiers inversés). */
/* Complément : un shelf de test (×2 sous 350 Hz) doit conserver l'énergie 2 (normalisation étape 5), l'ITD (phase nulle), */
/* et booster le grave d'un facteur 4 en énergie (6 dB). */

const E=(typeof require==="function"&&typeof module!=="undefined")?require("./extraire_script.js"):globalThis.__EXTRAIRE__; // chargement de la bibliothèque d'extraction (Node ou bac à sable)

function run(){ // exécute tous les cas de test et renvoie le rapport
  const cas=[]; // liste des vérifications
  const verif=(nom,attendu,obtenu,tol)=>{ // enregistre une vérification : nom, attendu, obtenu, tolérance absolue
    const ok = tol===undefined ? attendu===obtenu : Math.abs(obtenu-attendu)<=tol; // égalité stricte ou tolérance
    cas.push({nom, attendu, obtenu, ok}); // mémorisation du résultat
    return ok; // verdict
  };
  const VM=E.vmChaine(); // machine virtuelle de la chaîne avec ses stubs
  const {api, sofa, set, setSofa}=VM; // API compilée, fichier factice et pilotage des cases
  const energie=t=>{ let e=0; for(let i=0;i<t.L.length;i++) e+=t.L[i]*t.L[i]+t.R[i]*t.R[i]; return e; }; // énergie totale gauche + droite du noyau final
  // ---- A. calculerEqDiffus sur un fichier factice : invariant 1/D bin à bin, avec et sans inversion d'oreilles ----
  function verifierInvariant(earSwap){ // vérifie eqL·D=1 et eqR·D=1 pour un fichier à M=12 positions, N=64
    setSofa({N:64, sr:44100, M:12, R:2, earSwap, hrir:new Float64Array(12*2*64)}); // fichier factice : canal 0 = (m+1)/10, canal 1 = 2(m+1)/10 pour la mesure m
    for(let m=0;m<12;m++) for(let n=0;n<64;n++){ sofa.hrir[m*128+n]=(m+1)/10; sofa.hrir[m*128+64+n]=2*(m+1)/10; } // remplissage des deux récepteurs de chaque position
    api.calculerEqDiffus(); // calcul de l'égalisation tel que publié (une seule fois par chargement)
    const MM=sofa.eqM; // taille de FFT mémorisée par la fonction (puissance de 2 ≥ N + 2·L_PROX − 1 = 2048)
    const re=new Float64Array(MM), im=new Float64Array(MM); // tampons de la FFT de contrôle
    const acc0=new Float64Array(MM/2+1), acc1=new Float64Array(MM/2+1); // accumulateurs d'énergie indépendants, par récepteur du fichier
    for(let m=0;m<12;m++) for(const [off,acc] of [[0,acc0],[64,acc1]]){ // pour chaque position et chaque récepteur, la même FFT que la fonction
      re.fill(0); im.fill(0); // remise à zéro des tampons spectraux
      for(let n=0;n<64;n++) re[n]=sofa.hrir[m*128+off+n]; // canal paddé de zéros jusqu'à MM
      api.fftTab(re,im,false); // transformée directe
      for(let k=0;k<=MM/2;k++) acc[k]+=re[k]*re[k]+im[k]*im[k]; // énergie du bin k accumulée sur les positions
    }
    let binsVerifies=0, binsVides=0, ecartMax=0, gardeFou=true; // compteurs : bins avec de l'énergie, bins vides, écart maximal à 1, comportement du garde-fou
    for(let k=0;k<=MM/2;k++){ // pour chaque bin de 0 Hz à Nyquist
      const d0=Math.sqrt(acc0[k]/12), d1=Math.sqrt(acc1[k]/12); // modules moyens D(k) de chaque récepteur (moyenne RMS)
      if(d0<1e-9 && d1<1e-9){ // bin exactement vide (signaux constants : multiples de 64)
        binsVides++; // comptage
        if(sofa.eqL[k]!==1 || sofa.eqR[k]!==1) gardeFou=false; // le garde-fou documenté doit laisser l'égalisation à 1 sur un bin vide
        continue; // rien d'autre à vérifier sur ce bin
      }
      binsVerifies++; // un bin de plus contrôlé
      const cL=earSwap?d1:d0, cR=earSwap?d0:d1; // canal réellement mesuré par eqL / eqR : l'inversion échange les récepteurs
      ecartMax=Math.max(ecartMax, Math.abs(sofa.eqL[k]*cL-1), Math.abs(sofa.eqR[k]*cR-1)); // écart maximal à l'unité de l'invariant
    }
    verif("taille de FFT mémorisée eqM (N=64 → 2048) — earSwap="+earSwap, 2048, MM); // la même taille que le prétraitement : les bins coïncident
    verif("invariant eqL·D = 1 et eqR·D = 1 bin à bin — earSwap="+earSwap, 0, ecartMax, 1e-9); // l'inverse exact de la moyenne énergétique
    verif("garde-fou : égalisation unitaire sur les bins vides — earSwap="+earSwap, true, gardeFou); // aucune correction sur un bin sans énergie
    return binsVerifies; // nombre de bins réellement contrôlés (mesure du rapport)
  }
  const nb0=verifierInvariant(false); // campagne sans inversion d'oreilles (récepteur 1 = gauche, standard)
  const nb1=verifierInvariant(true); // campagne avec inversion (récepteur 1 = droite : earSwap)
  verif("nombre de bins non vides contrôlés (mesure, identique aux deux campagnes)", nb0, nb1); // 1025 − 32 bins multiples de 64 = 993 bins
  // ---- B. shelf de test : l'énergie 2, l'ITD et le boost du grave ----
  const N0=256; // retour à la configuration de référence de la documentation
  const Lb=new Float64Array(N0), Rb=new Float64Array(N0); // canaux bruts du HRIR factice
  Lb[62]=1; Rb[31]=1; // impulsion directe retardée à 90° (ITD brut ≈ 0,70 ms)
  const canaux=()=>[Float64Array.from(Lb), Float64Array.from(Rb)]; // copies fraîches à chaque appel
  setSofa({N:N0, sr:44100, M:1, R:2, earSwap:false, hrir:new Float64Array(2*N0)}); // fichier factice de la configuration de référence
  const MFFT=2048; // taille de FFT du prétraitement pour N=256
  const kGrave=Math.round(350*MFFT/44100); // 16 : bins sous la fréquence de coupure du shelf de test
  sofa.eqL=new Float64Array(MFFT/2+1); sofa.eqR=new Float64Array(MFFT/2+1); // modules d'égalisation factices
  for(let k=0;k<=MFFT/2;k++){ const g=k<=kGrave?2:1; sofa.eqL[k]=g; sofa.eqR[k]=g; } // échelon spectral volontairement brutal : ×2 sous 350 Hz, ×1 au-dessus (6 dB de boost de grave)
  sofa.eqM=MFFT; // taille mémorisée : la composition doit avoir lieu dans la même FFT
  set({dist:"100", eqOn:true, gdistOn:true, npts:"0", prec:"32"}); // égalisation cochlée avec le shelf de test
  const tShelf=api.traiterHRIR(...canaux(),90,0,44100); // noyau final avec l'égalisation en échelon
  verif("shelf de test : énergie 2 conservée (la normalisation étape 5 absorbe le boost)", 2.0, energie(tShelf), 0.02); // le niveau de sortie ne dépend pas de l'égalisation
  set({dist:"100", eqOn:false, gdistOn:true, npts:"0", prec:"32"}); // référence sans égalisation
  const tRef=api.traiterHRIR(...canaux(),90,0,44100); // noyau de référence pour les mêmes mesures
  const mRef=api.metriquesHRIR(tRef.L,tRef.R,300,44100); // ITD de référence à 300 Hz (bande du grave où le shelf est actif)
  const mShelf=api.metriquesHRIR(tShelf.L,tShelf.R,300,44100); // ITD du noyau égalisé à 300 Hz
  verif("shelf de test : ITD à 300 Hz inchangé (module seul, artefact de pré-écho < 0,05 ms)", mRef.itd, mShelf.itd, 0.05); // la phase nulle ne décale pas l'impulsion directe au sens de l'artefact documenté
  function energieGrave(t){ // énergie spectrale du canal gauche sous 350 Hz, mesurée dans la même taille de FFT que la chaîne
    const re=new Float64Array(MFFT), im=new Float64Array(MFFT); // tampons de la FFT de mesure
    for(let n=0;n<t.N;n++) re[n]=t.L[n]; // canal paddé de zéros
    api.fftTab(re,im,false); // transformée directe
    let e=0; for(let k=0;k<=kGrave;k++) e+=re[k]*re[k]+im[k]*im[k]; // somme des énergies des bins du grave
    return e; // énergie basse fréquence du noyau
  }
  const ratio=energieGrave(tShelf)/energieGrave(tRef); // rapport d'énergie de grave : théorie ×4 (6 dB), ici ×3,67 par la fuite de la troncature à 767 échantillons
  verif("shelf de test : énergie du grave multipliée par 4 (6 dB, tolérance large pour l'échelon brutal)", 4, ratio, 0.5); // le boost ×2 en module = ×4 en énergie, au partage de fuite près
  const passes=cas.filter(c=>c.ok).length; // nombre de vérifications réussies
  return { test:"Égalisation en champ diffus (étape 2a, V4.4)", passes, echecs:cas.length-passes, mesures:{binsControles:nb0}, cas }; // rapport complet avec la mesure de couverture
}

if (typeof module!=="undefined" && module.exports) module.exports={run}; // export Node.js

/* Exécution en ligne de commande : node test_eq_champ_diffus.js */
if (typeof require==="function" && require.main===module){ // si lancé directement
  const r=run(); // exécution des tests
  const fs=require("fs"); // accès fichiers
  fs.writeFileSync("results/resultats_eq_champ_diffus.json", JSON.stringify(r,null,2)); // sauvegarde du rapport
  console.log(r.passes+" réussites / "+r.echecs+" échecs"); // résumé console
}
