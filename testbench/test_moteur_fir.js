"use strict";
/* Campagne du moteur de convolution FIR maison (V4.6 → V4.10), exécutée sur le script PUBLIÉ de ../SOFA_Emulator.html. */
/* Le processeur AudioWorklet est extrait du gabarit CODE_NOYAU_FIR et piloté BLOC PAR BLOC dans une machine */
/* virtuelle (AudioWorkletProcessor et registerProcessor factices) : premier noyau direct, loi de convergence */
/* act→cible en P blocs exactement, reprise depuis l'état courant, quantification float16 des coefficients fondus, */
/* continuité inter-blocs de l'historique (retard > 128 échantillons), bascule directe et message d'arrêt. */
/* Côté thread principal : message complet d'installation via installerNoyau (bancs transférés, case de fondu) */
/* et repli ConvolverNode. Depuis la V4.7 : le processeur est réenregistré quand le sélecteur de fréquence recrée */
/* le contexte audio (l'ancienne promesse d'enregistrement périmée laissait la lecture morte). */
/* Depuis la V4.10 : blob: refusé par le chargeur de worklet (page locale file:// sur Edge/Chromium) */
/* → rechargement en URL data: portant exactement le code du processeur, motif mémorisé si double refus. */
/* Le moteur testé est EXACTEMENT celui que publiera le fichier, miroir de la cible DSP/FPGA. */

const E=(typeof require==="function"&&typeof module!=="undefined")?require("./extraire_script.js"):globalThis.__EXTRAIRE__; // chargement de la bibliothèque d'extraction (Node ou bac à sable)
const fs=(typeof require==="function")?require("fs"):null; // module standard, accès au fichier publié

async function run(){ // exécute tous les cas de test et renvoie le rapport (asynchrone : la section K attend les refus de addModule)
  const cas=[]; // liste des vérifications
  const verif=(nom,attendu,obtenu,tol)=>{ // enregistre une vérification : nom, attendu, obtenu, tolérance absolue
    const ok = tol===undefined ? attendu===obtenu : Math.abs(obtenu-attendu)<=tol; // égalité stricte ou tolérance
    cas.push({nom, attendu, obtenu, ok}); // mémorisation du résultat
    return ok; // verdict
  };
  const js=E.lireScript("../SOFA_Emulator.html"); // script complet de l'application publiée
  // ---- A. extraction et compilation du processeur dans une machine virtuelle ----
  const mTpl=js.match(/const CODE_NOYAU_FIR=`([\s\S]*?)`;/); // gabarit du worklet délimité par ses accents graves
  verif("source du processeur présente dans le script (gabarit CODE_NOYAU_FIR)", true, !!mTpl); // sans le gabarit, l'application retombe sur le repli
  const codeW=mTpl?mTpl[1]:""; // contenu du gabarit (source du processeur)
  verif("gabarit sans accent grave ni interpolation (intégrité du littéral)", true, !/`/.test(codeW) && !/\$\{/.test(codeW)); // un backtick ou ${ casserait la page entière
  const tolW=/^\s*$|^\s*\}|^\s*\}\};|^\s*\];|^\s*"use strict";/; // tolérances documentées : lignes vides, accolades fermantes seules, "use strict"
  const lignesW=codeW.split("\n"); // lignes de la source du processeur
  let sansComm=0; // compteur de lignes sans commentaire
  for(const l of lignesW){ if(tolW.test(l)) continue; if(!/\/\//.test(l) && !/\/\*/.test(l)) sansComm++; } // même contrainte que le script principal
  verif("commentaire français sur chaque ligne du processeur", 0, sansComm, 0); // le worklet suit la même convention que le fichier
  let capture=null; // capture de registerProcessor : {nom, Classe}
  const AWStub=class{ constructor(){ this.port={ onmessage:null, postMessage(){} }; } }; // AudioWorkletProcessor factice : seul this.port est utilisé par le constructeur
  const fabriqueW=new Function("AudioWorkletProcessor","registerProcessor","DataView","Float32Array","Math","console", codeW+"\nreturn NoyauFIR;"); // compilation du processeur tel que publié
  const ClasseW=fabriqueW(AWStub,(n,c)=>{capture={n,c};},DataView,Float32Array,Math,console); // instanciation avec les stubs : registerProcessor est capturé au passage
  verif("enregistrement du processeur sous le nom noyau-fir", true, capture!==null && capture.n==="noyau-fir" && typeof capture.c==="function"); // le thread principal crée le nœud sous ce nom exact
  const nouveau=()=>{ const p=new ClasseW(); p._msg=m=>p.port.onmessage({data:m}); return p; }; // instance neuve + envoi de message par le port factice
  const bloc=v=>Float32Array.from({length:128},()=>v); // bloc d'entrée constant (v) ou nul (0) selon l'argument
  const rendu=(p,x)=>{ const g=new Float32Array(128), d=new Float32Array(128); p.process([[x]],[[g,d]]); return [g,d]; }; // rend un bloc de 128 échantillons et renvoie les deux oreilles
  // ---- B. premier noyau : installation directe, sortie identité ----
  let p=nouveau(); // instance de test
  p._msg({N:1, cibG:new Float32Array([1]), cibD:new Float32Array([1]), q16:false, fondu:false, direct:true}); // Dirac identité sur les deux oreilles, mode direct
  const [y1G,y1D]=rendu(p,bloc(1)); // premier bloc rendu
  verif("premier noyau direct : convolution identité bit à bit (deux oreilles)", true, y1G[0]===1&&y1G[127]===1&&y1D[0]===1&&y1D[127]===1); // h=1 : y=x exactement, premier et dernier échantillon du bloc
  // ---- C. loi de convergence : le banc actif rejoint la cible en P blocs exactement ----
  p._msg({N:1, cibG:new Float32Array([2]), cibD:new Float32Array([2]), q16:false, fondu:true, paliers:4}); // cible amplitude 2, fondu en 4 blocs
  const attendus=[1.25,1.5,1.75,2.0]; // sorties attendues bloc par bloc (toutes valeurs exactes en binaire)
  const ecartBloc=[]; // écarts mesurés de chaque bloc
  for(let b=0;b<4;b++){ const [g]=rendu(p,bloc(1)); ecartBloc.push(g[0]); } // quatre blocs à entrée constante 1 : la sortie vaut la somme des coefficients
  verif("loi de convergence bloc par bloc (act+(cib−act)/restant) : sorties 1,25 / 1,5 / 1,75 / 2", true, ecartBloc.every((v,i)=>v===attendus[i])); // chaque pas vaut 1/restant du chemin restant, le dernier écrit la cible exacte
  const [yApres]=rendu(p,bloc(1)); // bloc suivant la fin de transition
  verif("état final stable après convergence : le banc actif reste EXACTEMENT la cible", true, yApres[0]===2); // restant=0 : plus aucun pas, la sortie est constante
  // ---- D. lissage comparé : le premier pas vaut 1/32 du saut (et non le saut entier du ConvolverNode) ----
  p=nouveau(); // instance neuve
  p._msg({N:1, cibG:new Float32Array([0]), cibD:new Float32Array([0]), q16:false, fondu:false, direct:true}); // banc actif initialisé à 0
  p._msg({N:1, cibG:new Float32Array([1]), cibD:new Float32Array([1]), q16:false, fondu:true, paliers:32}); // cible 1, fondu de 32 blocs
  let mono=true, premierPas=null; // monotonie de la transition et valeur du premier pas
  let prec=0; // sortie précédente
  for(let b=0;b<32;b++){ const [g]=rendu(p,bloc(1)); if(g[0]<prec-1e-12) mono=false; if(b===0) premierPas=g[0]; prec=g[0]; } // balayage des 32 blocs de la transition
  verif("premier pas du fondu = 1/32 du saut total (anti-craquement : un ConvolverNode sauterait de 1)", 1/32, premierPas, 0); // le saut le plus grand de toute la transition est le premier, déjà 32 fois plus faible qu'une bascule
  verif("transition monotone sans aucun retour en arrière", true, mono && prec===1); // convergence régulière jusqu'à la cible exacte
  // ---- E. reprise : une nouvelle cible en cours de transition part de l'état COURANT ----
  p=nouveau(); // instance neuve
  p._msg({N:1, cibG:new Float32Array([1]), cibD:new Float32Array([1]), q16:false, fondu:false, direct:true}); // act=1
  p._msg({N:1, cibG:new Float32Array([2]), cibD:new Float32Array([2]), q16:false, fondu:true, paliers:4}); // cible 2
  rendu(p,bloc(1)); // un bloc : act=1,25
  p._msg({N:1, cibG:new Float32Array([3]), cibD:new Float32Array([3]), q16:false, fondu:true, paliers:4}); // nouvelle cible 3 en cours de route
  const [yRep]=rendu(p,bloc(1)); // le pas suivant doit partir de 1,25 : act=1,25+(3−1,25)/4=1,6875
  verif("reprise depuis l'état courant : 1,25+(3−1,25)/4 = 1,6875 exactement", 1.6875, yRep[0], 0); // aucune transition n'est recommencée depuis zéro
  // ---- F. quantification float16 des coefficients fondus (grille de mots de la banc mémoire cible) ----
  const q16src=E.extraireFonction(js,"f32tof16")+"\n"+E.extraireFonction(js,"f16tof32")+"\n"+E.extraireFonction(js,"quant16")+"\nreturn quant16;"; // quantificateur de la page, extrait tel que publié
  const quant16=new Function("_cvt",q16src)(new DataView(new ArrayBuffer(4))); // compilation avec son tampon de conversion
  p=nouveau(); // instance neuve
  p._msg({N:4, cibG:new Float32Array([0,0,0,0]), cibD:new Float32Array([0,0,0,0]), q16:false, fondu:false, direct:true}); // act=0 sur 4 taps
  const cibF=new Float32Array([1/3, 0.1, 0.7, 1e-3]); // cible hors grille float16 pour rendre la quantification visible
  p._msg({N:4, cibG:cibF, cibD:cibF, q16:true, fondu:true, paliers:2}); // fondu quantifié en 2 blocs : le premier écrit act=cib/2 sur la grille
  rendu(p,bloc(0)); // un bloc (entrée nulle : seule la fusion des coefficients est observée)
  let ecartQ=0; // écart maximal à la grille demi-précision
  for(let k=0;k<4;k++){ const attendu=quant16(p.cibG[k]*0.5); ecartQ=Math.max(ecartQ, Math.abs(p.actG[k]-attendu)); } // le coefficient fondu doit être exactement la valeur quantifiée de cib/2
  verif("coefficients fondus quantifiés sur la grille float16 (égalité bit à bit avec quant16 de la page)", 0, ecartQ); // le banc actif vit sur la même grille de mots que la cible matérielle
  // ---- G. continuité inter-blocs : un retard de 200 échantillons traverse la frontière du bloc ----
  p=nouveau(); // instance neuve
  const Nret=300; // noyau de 300 taps
  const dirac=new Float64Array(Nret); dirac[200]=1; // Dirac retardé de 200 échantillons (>128 : traverse deux blocs)
  p._msg({N:Nret, cibG:Float32Array.from(dirac), cibD:Float32Array.from(dirac), q16:false, fondu:false, direct:true}); // installation directe du retard
  const x1=bloc(0); x1[0]=1; // premier bloc : une impulsion à l'échantillon 0, rien d'autre
  const [r1G]=rendu(p,x1); // le premier bloc ne peut rien rendre : l'impulsion est encore dans l'historique
  const x2=bloc(0); const [r2G]=rendu(p,x2); // deuxième bloc silencieux : l'impulsion ressort ici
  const x3=bloc(0); const [r3G]=rendu(p,x3); // troisième bloc : retour au silence complet
  verif("continuité inter-blocs : premier bloc rendu silencieux", 0, r1G[0]+r1G[72]+r1G[127]); // l'impulsion est encore en profondeur dans l'historique
  verif("continuité inter-blocs : le retard ressort à l'échantillon 72 du bloc 2 (et nulle part ailleurs)", true, r2G[72]===1 && r2G[71]===0 && r2G[73]===0); // 200 = 128 + 72 : l'historique glisse sans jamais se réinitialiser
  verif("continuité inter-blocs : bloc 3 entièrement silencieux", 0, r3G.reduce((a,v)=>a+v,0)); // l'impulsion est passée, aucune trace résiduelle
  // ---- H. cas limites : longueur différente, case décochée, arrêt ----
  p._msg({N:2, cibG:new Float32Array([0.5,0.5]), cibD:new Float32Array([0.5,0.5]), q16:false, fondu:true, paliers:8}); // changement de longueur : fondu impossible
  const [yNL]=rendu(p,bloc(1)); // le nouveau noyau doit être actif immédiatement
  verif("changement de longueur : installation directe du nouveau noyau (état stable atteint dès le bloc suivant)", true, yNL[127]===1 && p.restant===0); // un état de longueur différente ne peut pas être fondu : bascule immédiate documentée (l'historique repart vide, d'où le contrôle en fin de bloc)
  p._msg({N:2, cibG:new Float32Array([1,0]), cibD:new Float32Array([0,1]), q16:false, fondu:false, direct:false}); // case de fondu décochée : fondu=false
  const [yDecG,yDecD]=rendu(p,bloc(1)); // bascule directe au bloc suivant
  verif("case décochée : bascule directe au bloc suivant (comportement historique)", true, yDecG[0]===1&&yDecD[0]===1); // le banc actif est la cible exacte, sans transition
  p._msg({arret:true}); // message d'arrêt
  const [yArrG,yArrD]=rendu(p,bloc(1)); // rendu après libération
  verif("message d'arrêt : silence et libération des bancs et de l'historique", true, p.N===0 && yArrG[0]===0 && yArrD[0]===0); // plus aucun coefficient : sortie muette
  // ---- I. thread principal : installerNoyau envoie le message complet, et le repli affecte le convolveur ----
  const i0=js.indexOf("/* ================= Module indépendant"); // bannière du module V4.6
  const i1=js.indexOf("function applyHRIR"); // première fonction qui suit le module
  const texteMod=js.slice(i0,i1); // texte du module complet (gabarit, init et installerNoyau)
  let capM=null, capT=null; // message et liste de transfert capturés
  const nodeFir={fir:{port:{postMessage:(m,t)=>{capM=m; capT=t;}}}, conv:null}; // nœud factice de la source 0 : seul le moteur maison existe
  const externes={lissOn:true}; // état de la case de fondu, piloté de l'extérieur
  const fabriqueM=new Function("nodes","ctx","$","use16","URL","Blob","Float32Array","Math","console",
    "let playing=true;\n"+ // lecture simulée, modifiable par setPlaying
    texteMod+"\n"+ // module V4.6 tel que publié (gabarit CODE_NOYAU_FIR, initierMoteurFIR, installerNoyau)
    "return {installerNoyau:installerNoyau, FIR_PALIERS:FIR_PALIERS, setPlaying:v=>{playing=v;}};"); // API de pilotage du module compilé
  const $M=(id)=>id==="liss0"?{checked:externes.lissOn}:{checked:true,value:"100"}; // stub du DOM : seule la case de fondu de la source 0 est pilotée
  const URLM={createObjectURL:()=>"blob:test", revokeObjectURL(){}}; // stub d'URL d'objet (utilisé par initierMoteurFIR, non appelé ici)
  const apiM=fabriqueM([nodeFir,null,null],{audioWorklet:{addModule:async()=>{}}},$M,()=>true,URLM,class{},Float32Array,Math,console); // instanciation avec les stubs
  const hr={N:4, Lf:new Float32Array([0.25,0.5,0.75,1]), Rf:new Float32Array([1,0.75,0.5,0.25]), buf:{etiquette:"tampon-repli"}}; // coefficients d'installation factices (bancs + tampon de repli)
  apiM.installerNoyau(0,hr); // installation sur le nœud à moteur maison
  verif("message d'installation complet (N, bancs transférés sans copie, q16, fondu, paliers)", true, capM.N===4 && capM.cibG===hr.Lf && capM.cibD===hr.Rf && capM.q16===true && capM.fondu===true && capM.paliers===apiM.FIR_PALIERS && capM.direct===false && capT[0]===hr.Lf.buffer && capT[1]===hr.Rf.buffer); // le banc cible part au worklet en un seul message, transféré sans copie
  externes.lissOn=false; apiM.installerNoyau(0,hr); // case de fondu décochée : le message doit porter fondu=false
  verif("case décochée : le message porte fondu=false (bascule directe côté processeur)", false, capM.fondu); // le worklet interprète fondu=false comme une installation directe
  apiM.setPlaying(false); apiM.installerNoyau(0,hr); // hors lecture : direct=true
  verif("hors lecture : le message porte direct=true (installation immédiate)", true, capM.direct); // à l'ouverture du graphe, le premier noyau ne doit jamais être fondu
  const nodeConv={conv:{buffer:null}}; // nœud factice sans moteur maison : seul le convolveur de repli existe
  apiM.setPlaying(true); // retour en lecture pour le dernier cas
  fabriqueM([nodeConv,null,null],{audioWorklet:{addModule:async()=>{}}},$M,()=>true,URLM,class{},Float32Array,Math,console).installerNoyau(0,hr); // installation sur le nœud de repli
  verif("repli ConvolverNode : affectation directe du tampon stéréo", true, nodeConv.conv.buffer===hr.buf); // sans AudioWorklet, le comportement historique est conservé
  verif("durée du fondu (32 blocs de 128 échantillons) inférieure au pas de rotation de 100 ms", true, apiM.FIR_PALIERS*128/48000<0.1); // 85,3 ms : la transition se termine avant la cible suivante
  // ---- J. réenregistrement du processeur sur un contexte recréé (correction V4.7 : sélecteur de fréquence en lecture) ----
  let nbModules=0; // compteur d'enregistrements réellement tentés sur les contextes factices
  const vmInit=new Function("ctx0","URL","Blob","console",
    "let ctx=ctx0;\n"+ // le contexte audio est une VARIABLE du script publié, recréée par le sélecteur de fréquence
    texteMod+"\n"+ // module tel que publié : état moteurFIR/moteurCtx partagé entre tous les appels
    "return {initierMoteurFIR:initierMoteurFIR, setCtx:v=>{ctx=v;}};"); // API de pilotage : déclencher l'init et changer de contexte
  const ctxA={audioWorklet:{addModule:async()=>{nbModules++;}}}; // premier contexte factice : chaque enregistrement incrémente le compteur
  const ctxB={audioWorklet:{addModule:async()=>{nbModules++;}}}; // second contexte factice : celui que le sélecteur vient de recréer
  const init=vmInit(ctxA,URLM,class{},console); // instanciation sur le premier contexte (URL d'objet et Blob factices)
  init.initierMoteurFIR(); init.initierMoteurFIR(); // deux appels sur le MÊME contexte : la promesse d'enregistrement doit être partagée
  verif("une seule tentative d'enregistrement par contexte (promesse partagée)", true, nbModules===1); // le second appel ne doit pas relancer addModule
  init.setCtx(ctxB); // le sélecteur de fréquence recrée le contexte sous les pieds du module
  init.initierMoteurFIR(); // relance de la lecture sur le NOUVEAU contexte
  verif("contexte recréé : le processeur est réenregistré sur le nouveau contexte (correction V4.7)", true, nbModules===2); // sans correction, la promesse périmée laissait la lecture morte
  // ---- K. page locale file:// : le blob: du module est refusé par le chargeur de worklet (Edge/Chromium) → rechargement en URL data: (correction V4.10) ----
  const prefixeData="data:text/javascript;charset=utf-8,"; // préfixe de l'URL data: construite par le module V4.10
  let urls=[]; // URLs successives reçues par addModule du contexte factice
  const vmData=new Function("ctx0","URL","Blob","console",
    "let ctx=ctx0;\n"+ // contexte audio mutable, comme dans le script publié
    texteMod+"\n"+ // module tel que publié (V4.10 : double essai blob: puis data:, motif mémorisé)
    "return {initierMoteurFIR:initierMoteurFIR, CODE_NOYAU_FIR:CODE_NOYAU_FIR, etat:()=>({charge:moteurCharge, erreur:firErreur})};"); // API : init, code du processeur et état interne du moteur
  const ctxRefus={audioWorklet:{addModule:async u=>{ urls.push(u); if(urls.length===1) throw new Error("AbortError: Failed to load worklet module script: blob:null/…"); }}}; // contexte factice Edge/Chromium sur page locale : le blob: est refusé, le data: est accepté
  const apiD=vmData(ctxRefus,URLM,class{},console); // instanciation sur le contexte refuseur (Blob factice, URL d'objet stub)
  const okD=await apiD.initierMoteurFIR(); // tentative complète : blob refusé, puis data accepté (promesse attendue jusqu'au bout)
  verif("blob: refusé (page locale Edge/Chromium) : rechargement en URL data: et moteur FIR actif (correction V4.10)", true, okD===true && urls.length===2 && urls[1].startsWith(prefixeData) && apiD.etat().charge==="data"); // sans la correction, le premier refus basculait toute la lecture en repli ConvolverNode
  verif("l'URL data: porte EXACTEMENT le code du processeur (décodage identique)", true, decodeURIComponent(urls[1].slice(prefixeData.length))===apiD.CODE_NOYAU_FIR); // le module data: doit être le processeur publié, au caractère près
  let nAppels=0; // compteur d'appels addModule du contexte doublement refuseur
  const ctxDouble={audioWorklet:{addModule:async()=>{ nAppels++; throw new Error(nAppels===1?"AbortError: Failed to load worklet module script: blob:null/…":"NotAllowedError"); }}}; // contexte factice : blob refusé avec son message typique, PUIS data refusé (AudioWorklet réellement indisponible)
  const apiE=vmData(ctxDouble,URLM,class{},console); // nouvelle instance, état interne vierge
  const okE=await apiE.initierMoteurFIR(); // double refus : repli documenté vers le ConvolverNode
  verif("double refus : repli ConvolverNode et motif complet mémorisé pour l'indicateur du module 4", true, okE===false && !!apiE.etat().erreur && apiE.etat().erreur.includes("blob:null") && apiE.etat().erreur.includes("NotAllowedError")); // l'indicateur pourra nommer les DEUX refus, blob: en premier
  const passes=cas.filter(c=>c.ok).length; // nombre de vérifications réussies
  return { test:"Moteur de convolution FIR maison (V4.6/V4.7/V4.10)", passes, echecs:cas.length-passes, cas }; // rapport complet
}

if (typeof module!=="undefined" && module.exports) module.exports={run}; // export Node.js

/* Exécution en ligne de commande : node test_moteur_fir.js */
if (typeof require==="function" && require.main===module){ // si lancé directement
  (async()=>{ // la campagne est asynchrone (section K : refus de addModule attendus)
    const r=await run(); // exécution des tests
    fs.writeFileSync("results/resultats_moteur_fir.json", JSON.stringify(r,null,2)); // sauvegarde du rapport
    console.log(r.passes+" réussites / "+r.echecs+" échecs"); // résumé console
  })(); // appel immédiat de la boucle asynchrone
}

