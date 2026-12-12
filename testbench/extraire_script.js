"use strict";
/* Bibliothèque d'extraction : lit le script de ../SOFA_Emulator.html et compile les fonctions testables. */
/* Les campagnes V4.4/V4.5 testent ainsi TOUJOURS le fichier publié à la racine du dépôt : aucune copie manuelle à maintenir. */

const fs=require("fs"); // module standard du système de fichiers, aucune dépendance externe

function lireScript(chemin){ // renvoie le JavaScript complet embarqué dans SOFA_Emulator.html
  const html=fs.readFileSync(chemin||"../SOFA_Emulator.html","utf8"); // lecture du fichier publié (à la racine du dépôt, exécution depuis testbench/)
  return html.slice(html.indexOf("<script>")+8, html.lastIndexOf("</script>")); // découpe du texte entre les balises script
}

function extraireFonction(js, nom){ // extrait le texte complet d'une fonction nommée (accolades appariées)
  const i=js.indexOf("function "+nom); // point de départ de la définition dans le script
  if(i<0) throw new Error("fonction introuvable dans le script : "+nom); // diagnostic clair si le fichier a changé de forme
  let d=0, k=js.indexOf("{",i); // profondeur d'accolades et curseur de parcours
  for(;;){ // parcours jusqu'à l'accolade fermante qui correspond à la première ouverte
    const c=js[k]; // caractère courant
    if(c==="{")d++; // accolade ouverte : profondeur augmentée d'une unité
    else if(c==="}"){ d--; if(d===0) break; } // accolade fermante : profondeur diminuée, arrêt au retour à zéro
    k++; // caractère suivant
  }
  return js.slice(i,k+1); // texte complet de la fonction, de « function » à l'accolade finale incluse
}

const FONCTIONS_CHAINE=["distR","deg2rad","sphToUnit","distOreilles","correctionsProximite","biquadProximite","fftTab","moduleProximite","phaseNulleCanal","pretraiterProximite","calculerEqDiffus","traiterHRIR","use16","f32tof16","f16tof32","quant16","resampleHRIR","resampleSinc","resampleLinear","bpPasseBande","metriquesHRIR"]; // fonctions de la chaîne des 7 étapes couvertes par la non-régression, y compris la quantification float16 de l'étape 7 (hrirBuffer est exclue : elle dépend du DOM et du contexte audio réel)

function vmChaine(chemin){ // compile la chaîne des 7 étapes avec ses stubs d'interface ($) et de fichier (sofa)
  const js=lireScript(chemin); // script complet de l'application publiée
  let texte=""; // accumulateur du texte des fonctions extraites
  for(const n of FONCTIONS_CHAINE) texte+=extraireFonction(js,n)+"\n"; // collage des définitions dans l'ordre d'appel
  const etat={dist:"100", npts:"0", prec:"32", rsq:"sinc", gdistOn:true, spatOn:true, eqOn:true}; // état simulé des curseurs et cases du module Rendu (défauts de l'interface)
  const sofa={}; // objet SOFA persistant : muté champ par champ, jamais remplacé (la fermeture garde la référence)
  const $=(id)=>({ value: etat[id], checked: id==="gdist"?etat.gdistOn : (id==="spat"?etat.spatOn : (id==="eqdf"?etat.eqOn : true)) }); // stub des éléments du DOM : valeur du champ et état de la case à cocher
  const ctxRefuse={createBuffer:()=>{throw new Error("AudioContext inattendu dans un test de chaîne");}}; // contexte audio factice : la chaîne ne doit jamais y toucher
  const fabrique=new Function("sofa","$","ctx","_cvt","TETE_A","R0","K_OMBRE","FREQ_PROX","L_PROX","FEN_TRONC","MET_Q","MET_SEC","Float64Array","Float32Array","Math","console", texte+"\nreturn {traiterHRIR:traiterHRIR, calculerEqDiffus:calculerEqDiffus, metriquesHRIR:metriquesHRIR, fftTab:fftTab};"); // compilation des fonctions dans une portée fermée, les identifiants globaux deviennent des paramètres
  const api=fabrique(sofa,$,ctxRefuse,new DataView(new ArrayBuffer(4)),0.0875,1.7,1.5,350,512,16,2,2,Float64Array,Float32Array,Math,console); // instanciation avec les constantes exactes de l'application (tampon de conversion IEEE-754, tête, distance de mesure, ombre K, filtre de proximité, fondu de troncature, métriques)
  return { api, sofa, set(v){ Object.assign(etat,v); }, setSofa(s){ for(const k of Object.keys(sofa)) delete sofa[k]; Object.assign(sofa,s); } }; // API de pilotage : cases simulées et fichier SOFA factice
}

function tamponFactice(L, g, d){ // AudioBuffer factice de L échantillons dont les canaux sont remplis par les fonctions g et d (traçage des mélanges)
  const ch=[Float32Array.from({length:L},(_,n)=>g(n)), Float32Array.from({length:L},(_,n)=>d(n))]; // deux canaux remplis échantillon par échantillon
  return { length:L, ch, copyToChannel(a,i){ this.ch[i]=Float32Array.from(a); }, getChannelData(i){ return this.ch[i]; } }; // interface minimale utilisée par le module : longueur, copie et lecture de canaux
}

function vmLissage(chemin){ // compile le module de lissage V4.5 avec des minuteries CAPTURÉES (aucune attente réelle : les tests déclenchent les paliers eux-mêmes)
  const js=lireScript(chemin); // script complet de l'application publiée
  const i0=js.indexOf("/* ================= Module indépendant"); // bannière du module de lissage
  const i1=js.indexOf("function applyHRIR"); // première fonction qui suit le module dans le fichier
  if(i0<0||i1<0||i1<i0) throw new Error("module de lissage introuvable dans le script"); // diagnostic si la structure du fichier change
  const texte=js.slice(i0,i1); // texte du module complet : constantes LISS_*, états liss* et fonction installerNoyau
  const minuteries={liste:[], tid:0}; // minuteries capturées : {id, f, d} — le temps est piloté par le test, pas par l'horloge
  const externes={lissOn:true}; // état de la case « lissage » de la source 0, piloté de l'extérieur
  const convs=[{buffer:null},{buffer:null},{buffer:null}]; // trois convolveurs factices : une simple propriété buffer chacun
  const nodes=convs.map(c=>({conv:c})); // nœuds actifs factices au format du module : {src, conv, gain}
  const ctx={sampleRate:48000, createBuffer:(c,L,sr)=>tamponFactice(L,()=>0,()=>0)}; // contexte audio factice : seule la création de tampon est utilisée par le fondu
  const fabrique=new Function("nodes","ctx","minuteries","externes","Float32Array","Math","console",
    "const setTimeout=(f,d)=>{ minuteries.liste.push({id:++minuteries.tid, f, d}); return minuteries.tid; };\n"+ // capture des minuteries du module : elles s'empilent au lieu d'attendre
    "let playing=true;\n"+ // lecture simulée, modifiable par setPlaying
    "const $=(id)=>id===\"liss0\"?{checked:externes.lissOn}:{checked:true,value:\"100\"};\n"+ // stub du DOM : seule la case de lissage de la source 0 est pilotée
    texte+"\n"+ // module de lissage tel que publié (constantes et fonction installerNoyau)
    "return {installerNoyau:installerNoyau, lissGen:lissGen, lissG:lissG, lissD:lissD, LISS_PALIERS:LISS_PALIERS, LISS_PAS_MS:LISS_PAS_MS, setPlaying:v=>{playing=v;}};"); // compilation dans une portée fermée, le module est exécuté tel quel
  const api=fabrique(nodes,ctx,minuteries,externes,Float32Array,Math,console); // instanciation avec les convolveurs factices et la file des minuteries
  return { api, convs, nodes, minuteries, externes, tamponFactice }; // API de pilotage : module compilé, convolveurs, file des minuteries et fabrique de tampons
}

if (typeof module!=="undefined" && module.exports) module.exports={lireScript, extraireFonction, vmChaine, vmLissage, tamponFactice, FONCTIONS_CHAINE}; // export Node.js
