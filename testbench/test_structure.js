"use strict";
/* Campagne de structure du fichier PUBLIÉ ../SOFA_Emulator.html (garde-fous de publication). */
/* Vérifie : syntaxe compilable du script, 7 blocs d'étape, absence d'identifiants dupliqués, */
/* présence des cases et curseurs attendus (dont le bouton « Position aléatoire » V4.8 et son grisage pendant */ /* la rotation), ordre case de rotation → case de fondu dans les blocs source, */
/* un commentaire français sur CHAQUE ligne de script (tolérances documentées), le numéro de version, */ /* le bloc Compatibilités sous les Notes et l'indicateur de moteur du module 4 (V4.9). */

const E=(typeof require==="function"&&typeof module!=="undefined")?require("./extraire_script.js"):globalThis.__EXTRAIRE__; // chargement de la bibliothèque d'extraction (Node ou bac à sable)
const fs=(typeof require==="function")?require("fs"):null; // module standard, accès au fichier publié

function run(){ // exécute tous les cas de test et renvoie le rapport
  const cas=[]; // liste des vérifications
  const verif=(nom,attendu,obtenu,tol)=>{ // enregistre une vérification : nom, attendu, obtenu, tolérance absolue
    const ok = tol===undefined ? attendu===obtenu : Math.abs(obtenu-attendu)<=tol; // égalité stricte ou tolérance
    cas.push({nom, attendu, obtenu, ok}); // mémorisation du résultat
    return ok; // verdict
  };
  const html=fs.readFileSync("../SOFA_Emulator.html","utf8"); // fichier publié à la racine du dépôt
  const js=E.lireScript("../SOFA_Emulator.html"); // script complet embarqué dans le fichier
  // ---- 1. syntaxe : le script doit se compiler sans erreur (sans être exécuté) ----
  let syntaxeOk=true, erreurSyntaxe=""; // verdict et message d'éventuelle erreur
  try{ new Function(js); }catch(e){ syntaxeOk=false; erreurSyntaxe=e.message; } // compilation en sandbox : validation de syntaxe sans aucun effet de bord
  verif("syntaxe du script compilable par new Function", true, syntaxeOk); // la moindre erreur de syntaxe casse l'application entière
  // ---- 2. les 7 blocs d'étape du module Rendu ----
  const nbEtapes=(html.match(/class="etape"/g)||[]).length; // compte les div d'étape de la chaîne (étapes 1 à 7)
  verif("nombre de blocs d'étape dans le module Rendu", 7, nbEtapes); // la chaîne affiche exactement 7 étapes
  // ---- 3. identifiants du DOM : aucun doublon, cases et curseurs attendus présents ----
  const ids=html.match(/id="[^"]*"/g)||[]; // tous les attributs id du fichier (y compris les gabarits des blocs source)
  const uniques=new Set(ids); // ensemble des identifiants distincts
  verif("aucun identifiant dupliqué dans le fichier", ids.length, uniques.size); // chaque gabarit de bloc source n'apparaît qu'une fois, les autres ids sont uniques
  const requis=["interp","flip","spat","eqdf","dist","kombre","srSel","rsq","npts","gdist","prec","id=\"rot${i}\"","id=\"liss${i}\"","id=\"az${i}\"","id=\"el${i}\"","id=\"gain${i}\"","id=\"alea${i}\""]; // cases, curseurs et bouton aléatoire V4.8 attendus dans le fichier publié
  const absents=requis.filter(id=>!html.includes(id)); // liste des contrôles manquants
  verif("présence des cases, curseurs et boutons attendus (égalisation 2a, fondu V4.6, rotation, aléatoire V4.8, 7 étapes)", true, absents.length===0); // strictement tous les contrôles doivent exister dans le fichier publié
  verif("bouton « Position aléatoire » (V4.8) désactivé au chargement dans le gabarit des blocs source", true, /id="alea\$\{i\}" disabled/.test(html)); // le bouton part grisé, comme les curseurs, tant que la source n'est pas chargée
  verif("bouton « Position aléatoire » grisé pendant la rotation automatique (logique de refreshButtons)", true, html.includes("$(\"alea\"+i).disabled=off || $(\"rot\"+i).checked")); // V4.8 : la rotation garde la main sur l'azimut, le tirage aléatoire est figé
  // ---- 4bis. V4.9 : bloc Compatibilités sous les Notes, indicateur de moteur dans le module 4 ----
  const iNotes=html.indexOf("<h2>Notes</h2>"); // position du bloc Notes
  const iComp=html.indexOf("<h2>Compatibilités</h2>"); // position du bloc Compatibilités (V4.9)
  verif("bloc Compatibilités présent APRÈS les Notes", true, iNotes>=0 && iComp>iNotes); // V4.9 : la carte Compatibilités suit la carte Notes
  verif("indicateur du moteur de rendu (FIR maison / ConvolverNode) présent dans le module 4", true, html.includes("id=\"moteurInfo\"") && html.includes("majMoteur")); // V4.9 : la ligne d'état du module 4 et sa fonction de mise à jour doivent exister
  // ---- 4ter. V4.11 : export CSV mesuré ou grille interpolée aux pas réglables ----
  verif("sélecteur de mode d'export CSV (mesurées/interpolées) et champs de pas présents", true, html.includes("id=\"csvMode\"") && html.includes("id=\"pasAz\"") && html.includes("id=\"pasEl\"") && /value="mes"/.test(html) && /value="interp"/.test(html)); // V4.11 : le mode et les deux pas d'angle doivent exister dans la carte 1
  verif("grille interpolée : compression azimutale en cos(élévation) vers les pôles", true, html.includes("grilleInterpolee") && html.includes("Math.cos(el*Math.PI/180)")); // V4.11 : moins de points vers le zénith, comme les grilles de mesure
  // ---- 4. ordre des cases dans les blocs source : rotation puis fondu dessous ----
  const iRot=html.indexOf("id=\"rot${i}\""); // position de la case de rotation automatique dans le gabarit
  const iLiss=html.indexOf("id=\"liss${i}\""); // position de la case de fondu dans le même gabarit
  verif("case de fondu placée APRÈS la case de rotation automatique (blocs source)", true, iRot>=0 && iLiss>iRot); // « en dessous de rotation automatique » : ordre du gabarit
  verif("case de fondu cochée par défaut (module anti-craquements actif au chargement)", true, /id="liss\$\{i\}" checked/.test(html)); // le fondu est actif par défaut dans le gabarit des 3 sources
  // ---- 5. un commentaire français sur chaque ligne de script ----
  const lignes=js.split("\n"); // lignes du script
  const tolerance=/^\s*$|^\s*\}|^\s*\}\};|^\s*\];|^\s*"use strict";|^\s*\}\s*\)\s*;/; // tolérances historiques : lignes vides, accolades fermantes seules, "use strict";
  let sansCommentaire=0, exemples=[]; // nombre de lignes fautives et premiers exemples pour le diagnostic
  for(let i=0;i<lignes.length;i++){ // pour chaque ligne du script
    if(tolerance.test(lignes[i])) continue; // tolérance documentée : pas de commentaire exigé
    if(!/\/\//.test(lignes[i]) && !/\/\*/.test(lignes[i])){ sansCommentaire++; if(exemples.length<3) exemples.push("ligne "+(i+1)); } // ligne de code sans aucun commentaire
  }
  verif("nombre de lignes de script sans commentaire (tolérances documentées)", 0, sansCommentaire, 0); // contrainte permanente : un commentaire français par ligne de code
  // ---- 6. numéro de version affiché ----
  const version=(js.match(/const VERSION="([^"]*)"/)||[])[1]; // constante de version du script
  verif("constante VERSION du script", "4.11", version); // la version publiée et le banc doivent être alignés
  const passes=cas.filter(c=>c.ok).length; // nombre de vérifications réussies
  return { test:"Structure du fichier publié (V4.11)", passes, echecs:cas.length-passes, mesures:{lignesScript:lignes.length, ids:ids.length, erreurSyntaxe}, cas }; // rapport complet avec mesures
}

if (typeof module!=="undefined" && module.exports) module.exports={run}; // export Node.js

/* Exécution en ligne de commande : node test_structure.js */
if (typeof require==="function" && require.main===module){ // si lancé directement
  const r=run(); // exécution des tests
  fs.writeFileSync("results/resultats_structure.json", JSON.stringify(r,null,2)); // sauvegarde du rapport
  console.log(r.passes+" réussites / "+r.echecs+" échecs"); // résumé console
}

