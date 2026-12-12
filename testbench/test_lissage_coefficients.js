"use strict";
/* Campagne du module de lissage temporel des coefficients (V4.5), sur le script PUBLIÉ de ../SOFA_Emulator.html. */
/* Le module est compilé avec des minuteries CAPTURÉES : les paliers du fondu sont déclenchés manuellement, sans aucune attente. */
/* Propriétés vérifiées : case décochée ou hors lecture = affectation directe (comportement historique exact), */
/* fondu de 8 paliers de 12 ms en demi-cosinus, fusion avec padding des longueurs différentes, */
/* tampon cible EXACT installé au dernier palier, reprise depuis le dernier état écrit, paliers obsolètes inertes, */
/* annulation par saut de génération (stop), enchaînement de cibles plus rapides que la transition. */

const E=(typeof require==="function"&&typeof module!=="undefined")?require("./extraire_script.js"):globalThis.__EXTRAIRE__; // chargement de la bibliothèque d'extraction (Node ou bac à sable)

function run(){ // exécute tous les cas de test et renvoie le rapport
  const cas=[]; // liste des vérifications
  const verif=(nom,attendu,obtenu,tol)=>{ // enregistre une vérification : nom, attendu, obtenu, tolérance absolue
    const ok = tol===undefined ? attendu===obtenu : Math.abs(obtenu-attendu)<=tol; // égalité stricte ou tolérance
    cas.push({nom, attendu, obtenu, ok}); // mémorisation du résultat
    return ok; // verdict
  };
  const A=0.5*(1-Math.cos(Math.PI/8)); // progression du premier palier du demi-cosinus : α₁ ≈ 0,0380602337
  function scenario(){ // remet le module au repos et renvoie ses objets de pilotage (source 0)
    const S=E.vmLissage(); // machine virtuelle fraîche : convolveurs factices et file de minuteries vide
    S.prec=E.tamponFactice(4,()=>10,()=>20); // noyau précédent : constant 10 à gauche, 20 à droite
    S.convs[0].buffer=S.prec; // installation du noyau précédent dans le convolveur de la source 0
    S.cible=E.tamponFactice(6,n=>n<4?0:7, n=>n<4?0:-7); // noyau cible PLUS LONG : les 2 échantillons supplémentaires tracent le padding
    S.externes.lissOn=true; // case de lissage cochée par défaut
    S.api.setPlaying(true); // lecture active par défaut
    return S; // contexte du scénario
  }
  // ---- 1. case décochée : affectation directe, aucune minuterie ----
  { const S=scenario(); S.externes.lissOn=false; // case de la source 0 décochée
    S.api.installerNoyau(0,S.cible); // demande d'installation
    verif("case décochée : affectation directe du tampon cible", true, S.convs[0].buffer===S.cible); // le convolveur reçoit immédiatement la cible
    verif("case décochée : aucune minuterie programmée", 0, S.minuteries.liste.length); // pas de fondu : comportement historique exact
    verif("case décochée : la génération a tout de même avancé (les transitions antérieures sont invalidées)", true, S.api.lissGen[0]>=1); // chaque installation invalide les paliers précédents
  }
  // ---- 2. hors lecture : affectation directe même cochée ----
  { const S=scenario(); S.api.setPlaying(false); // lecture arrêtée
    S.api.installerNoyau(0,S.cible); // demande d'installation
    verif("hors lecture : affectation directe du tampon cible", true, S.convs[0].buffer===S.cible && S.minuteries.liste.length===0); // rien ne joue : aucun fondu nécessaire
  }
  // ---- 3. fondu nominal : 8 paliers, cadence, conservation du précédent au départ ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // demande d'installation en lecture, case cochée
    verif("fondu : le noyau précédent reste en place au départ (aucune installation immédiate)", true, S.convs[0].buffer===S.prec); // le premier palier n'arrive qu'à 12 ms
    verif("fondu : 8 minuteries programmées", 8, S.minuteries.liste.length); // un palier par progression de la rampe
    verif("fondu : cadence des paliers 12, 24, …, 96 ms", "12,24,36,48,60,72,84,96", S.minuteries.liste.map(t=>t.d).join(",")); // transition de 96 ms, terminée avant le pas de rotation de 100 ms
    S.minuteries.liste.forEach(t=>t.f()); // déclenchement des 8 paliers dans l'ordre de programmation
    verif("fondu : le dernier palier installe le tampon cible EXACT (identité de référence)", true, S.convs[0].buffer===S.cible); // l'état final est identique au mode direct : exports et golden model inchangés
    verif("fondu : état de transition remis au repos à la fin", true, S.api.lissG[0]===null && S.api.lissD[0]===null); // plus de point de départ mémorisé
  }
  // ---- 4. palier 4 isolé : demi-cosinus exact et padding du canal le plus court ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // nouvelle transition
    S.minuteries.liste[3].f(); // déclenchement du seul palier k=4 : α = 0,5
    verif("palier 4 : α = 0,5 → fusion exacte du canal gauche (0,5·10 + 0,5·0)", 5, S.convs[0].buffer.ch[0][0], 1e-12); // moitié précédent, moitié cible
    verif("palier 4 : canal droit fusionné (0,5·20 + 0,5·0)", 10, S.convs[0].buffer.ch[1][3], 1e-12); // même règle sur l'autre oreille
    verif("palier 4 : padding du noyau précédent plus court (0,5·0 + 0,5·7 = 3,5)", 3.5, S.convs[0].buffer.ch[0][4], 1e-12); // l'échantillon 4 n'existe pas dans le précédent : il vaut zéro dans la fusion
  }
  // ---- 5. palier 1 : démarrage à pente nulle du demi-cosinus ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // nouvelle transition
    S.minuteries.liste[0].f(); // déclenchement du seul palier k=1
    const alphaObtenu=1-S.convs[0].buffer.ch[0][0]/10; // le canal vaut (1−α)·10 : α = 1 − canal/10
    verif("palier 1 : α₁ = 0,5·(1−cos(π/8)) — démarrage à pente nulle (tolérance float32)", A, alphaObtenu, 1e-6); // la rampe commence doucement : aucun à-coup de vitesse
  }
  // ---- 6. interruption par une nouvelle cible : reprise depuis le dernier état écrit ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // première transition
    S.minuteries.liste[0].f(); S.minuteries.liste[1].f(); // deux paliers joués : un état intermédiaire est mémorisé
    const cible2=E.tamponFactice(4,()=>100,()=>-100); // nouvelle cible arrivant avant la fin du fondu
    S.api.installerNoyau(0,cible2); // interruption : la génération avance, une nouvelle transition est programmée
    S.minuteries.liste.forEach(t=>t.f()); // déclenchement de tous les paliers restants, toutes générations confondues
    verif("interruption : les paliers aboutissent à la nouvelle cible EXACTE", true, S.convs[0].buffer===cible2); // la transition interrompue converge vers la dernière cible demandée
    const S2=scenario(); // scénario propre pour mesurer la valeur exacte de la reprise
    S2.api.installerNoyau(0,S2.cible); // première transition
    S2.minuteries.liste[0].f(); S2.minuteries.liste[1].f(); // deux paliers joués : état intermédiaire mémorisé
    const etat=S2.convs[0].buffer.ch[0][0]; // dernier état écrit par le fondu (valeur float32)
    S2.api.installerNoyau(0,cible2); // interruption : le nouveau fondu doit repartir de cet état
    S2.minuteries.liste.filter(t=>t.d===12).pop().f(); // seul le NOUVEAU palier k=1 (délai 12 ms, dernier de la liste) doit écrire
    const valeurAttendue=Float32Array.from([(1-A)*etat+A*100])[0]; // théorie : fusion du dernier état écrit vers la nouvelle cible, arrondie en float32 comme le module
    verif("interruption : le fondu repart du DERNIER ÉTAT ÉCRIT (pas du noyau précédent)", valeurAttendue, S2.convs[0].buffer.ch[0][0], 1e-5); // continuité parfaite en cas de cibles successives
  }
  // ---- 7. palier obsolète : une génération dépassée n'écrit rien ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // première transition
    S.minuteries.liste[0].f(); S.minuteries.liste[1].f(); // deux paliers joués
    const etatAvant=S.convs[0].buffer.ch[0][0]; // état courant avant l'interruption
    S.api.installerNoyau(0,E.tamponFactice(4,()=>100,()=>-100)); // interruption : la première génération devient obsolète
    const palierObsolet=S.minuteries.liste.find(t=>t.d===36 && t.f); // ancien palier k=3 de la première génération (36 ms)
    palierObsolet.f(); // déclenchement manuel du palier périmé
    verif("palier obsolète : un ancien palier s'exécute sans RIEN écrire (compteur de génération)", etatAvant, S.convs[0].buffer.ch[0][0]); // le buffer est inchangé
  }
  // ---- 8. stop : le saut de génération empêche toute installation ----
  { const S=scenario(); S.api.installerNoyau(0,S.cible); // transition en cours
    S.api.lissGen[0]++; // simulation du stop() de l'application : la génération saute, les paliers s'auto-neutralisent
    S.minuteries.liste.forEach(t=>t.f()); // tous les paliers s'exécutent
    verif("stop : la cible n'est JAMAIS installée après l'arrêt", false, S.convs[0].buffer===S.cible); // le dernier palier de la génération dépassée est inerte
  }
  // ---- 9. cibles successives plus rapides que la transition ----
  { const S=scenario(); // scénario de rotation rapide : une nouvelle cible avant la fin de chaque fondu
    for(let r=0;r<5;r++) S.api.installerNoyau(0,E.tamponFactice(4,()=>r*10,()=>-r*10)); // 5 installations successives sans déclencher les paliers
    S.minuteries.liste.sort((a,b)=>a.d-b.d||a.id-b.id).forEach(t=>t.f()); // déclenchement de toutes les minuteries dans l'ordre chronologique
    verif("rotation rapide : le dernier pas demandé est installé EXACTEMENT", 40, S.convs[0].buffer.ch[0][0]); // la cible finale du cinquième pas (r=4 → 40) finit par s'installer
    verif("rotation rapide : état de transition remis au repos", true, S.api.lissG[0]===null); // la file des minuteries est épuisée, l'état est propre
  }
  const passes=cas.filter(c=>c.ok).length; // nombre de vérifications réussies
  return { test:"Lissage temporel des coefficients (V4.5)", passes, echecs:cas.length-passes, cas }; // rapport complet
}

if (typeof module!=="undefined" && module.exports) module.exports={run}; // export Node.js

/* Exécution en ligne de commande : node test_lissage_coefficients.js */
if (typeof require==="function" && require.main===module){ // si lancé directement
  const r=run(); // exécution des tests
  const fs=require("fs"); // accès fichiers
  fs.writeFileSync("results/resultats_lissage_coefficients.json", JSON.stringify(r,null,2)); // sauvegarde du rapport
  console.log(r.passes+" réussites / "+r.echecs+" échecs"); // résumé console
}
