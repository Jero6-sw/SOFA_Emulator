Attribute VB_Name = "M_GenPkgCoeffs"
Option Explicit

' ============================================================================
' Module M_GenPkgCoeffs : convertit l'export CSV du spatialiseur binaural SOFA
' vers le package pkg_coeffs.vhd du FPGA (coefficients Q1.15, 16 bits signes).
' Documentation : mirroring_coefs.md (racine du depot) et README.md du dossier.
'
' Convention azimut FPGA : 0 deg = avant, positif HORAIRE (vers la droite).
' Seule la moitie 0..180 deg est stockee ; l'autre moitie est rendue par le
' miroir R(+t) = L(-t) (cf. mirroring_coefs.md). Les vecteurs des azimuts 0
' et 180 deg (plan median) sont partages entre les deux oreilles.
'
' ROBUSTESSE : le module s'adapte aux donnees d'entree, rien n'est presuppose :
'  - nombre de positions et de coefficients par canal lus dans le CSV ;
'  - format des coefficients auto-detecte : entier 16 bits signe Q1.15
'    (export v4.12 et ulterieurs), float16 hexa ou float32 hexa (exports
'    anterieurs), grace a la ligne "# valeurs:" des metadonnees ;
'  - anneaux d'elevation et liste d'azimuts de chaque anneau deduits du CSV
'    (grille mesuree ou interpolee, azimuts comprimes ou non) ;
'  - selection interactive des anneaux a generer (defaut : tous les detectes).
'
' Le module genere, avec le nommage du projet (suffixe ELV_) :
'  - pkg_coeffs.vhd   : C_NB_COEF, type, C_AZIMUTH_NULL, puis par anneau
'    C_LR_COEF_0_ELV_x, C_LEFT_COEF_a_ELV_x, C_LR_COEF_180_ELV_x,
'    C_RIGHT_COEF_a_ELV_x (a = azimuts reels de l'anneau, arrondis) ;
'  - maj_pkg_son3d.vhd : extrait a recopier dans pkg_son3d.vhd
'    (C_NB_ELEVATION, C_NB_AZIMUTH_x, C_AZIMUTH_ELV_x, C_ELEV_AZIMUTH),
'    anneaux de taille differente bourres de C_AZIMUTH_NULL.
' ============================================================================

' ---- chemins par defaut (modifiables dans les boites de dialogue) ----
Private Const CHEMIN_CSV_DEFAUT As String = "C:\SOFA\hrir_complet_HUTUBS_pp1_egalise_dist25pc_826positions_128coef_32000Hz_int16q15.csv"
Private Const CHEMIN_VHD_DEFAUT As String = "C:\SOFA\pkg_coeffs.vhd"
Private Const CHEMIN_SON3D_DEFAUT As String = "C:\SOFA\maj_pkg_son3d.vhd"
Private Const NB_VECT_MAX As Long = 2048      ' garde-fou : nombre max de vecteurs generes
Private Const TOL_ELEV As Double = 0.25      ' tolerance de regroupement des elevations (deg)

' ---- donnees chargees (taille deduite du CSV) ----
Private nbPos As Long                        ' nombre de positions valides chargees
Private nbCoef As Long                       ' coefficients par canal (deduit de la 1re ligne)
Private posAz() As Double                    ' azimut FPGA normalise [0,360[ de chaque position
Private posEl() As Double                    ' elevation en degres
Private posHL() As Double                    ' canal gauche  (position, coefficient)
Private posHR() As Double                    ' canal droit   (position, coefficient)
Private fmtCoef As String                    ' format detecte : "int16" | "f16" | "f32"
Private nbSaut As Long                       ' lignes de donnees sautees (invalides)
Private nbDup As Long                        ' positions en doublon ignorees
Private premSaut As String                   ' premiere ligne sautee, pour le diagnostic

' ============================================================================
' Tests de format et decodage des coefficients
' ============================================================================
Private Function EstHexa(s As String) As Boolean
  ' vrai si la chaine est non vide et composee uniquement de chiffres hexa
  Dim i As Long, c As String                 ' indice, caractere courant
  If Len(s) = 0 Then EstHexa = False: Exit Function ' chaine vide : refus
  For i = 1 To Len(s)                        ' parcours des caracteres
    c = LCase$(Mid$(s, i, 1))
    If InStr("0123456789abcdef", c) = 0 Then EstHexa = False: Exit Function
  Next i
  EstHexa = True                             ' tous les caracteres sont hexa
End Function

Private Function EstEntier(s As String) As Boolean
  ' vrai si la chaine est un entier decimal signe
  Dim i As Long, c As String, corps As String ' indice, caractere, chaine sans signe
  If Len(s) = 0 Then EstEntier = False: Exit Function ' chaine vide : refus
  corps = s
  If Left$(corps, 1) = "-" Or Left$(corps, 1) = "+" Then corps = Mid$(corps, 2) ' signe facultatif
  If Len(corps) = 0 Then EstEntier = False: Exit Function ' signe seul : refus
  For i = 1 To Len(corps)                    ' il ne doit rester que des chiffres
    c = Mid$(corps, i, 1)
    If InStr("0123456789", c) = 0 Then EstEntier = False: Exit Function
  Next i
  EstEntier = True                           ' entier decimal valide
End Function

Private Function EstDecimal(s As String) As Boolean
  ' vrai si la chaine est un nombre decimal signe, point decimal (jamais la virgule)
  Dim i As Long, c As String, corps As String ' indice, caractere, chaine sans signe
  Dim apresPoint As Boolean                  ' un point a-t-il deja ete rencontre ?
  If Len(s) = 0 Then EstDecimal = False: Exit Function ' chaine vide : refus
  corps = s
  If Left$(corps, 1) = "-" Or Left$(corps, 1) = "+" Then corps = Mid$(corps, 2) ' signe facultatif
  If Len(corps) = 0 Then EstDecimal = False: Exit Function ' signe seul : refus
  If corps = "." Then EstDecimal = False: Exit Function ' point seul : refus
  apresPoint = False
  For i = 1 To Len(corps)                    ' chiffres et un seul point au maximum
    c = Mid$(corps, i, 1)
    If c = "." Then
      If apresPoint Then EstDecimal = False: Exit Function ' deux points : refus
      apresPoint = True
    ElseIf InStr("0123456789", c) = 0 Then
      EstDecimal = False: Exit Function      ' caractere inattendu : refus
    End If
  Next i
  EstDecimal = True                         ' nombre decimal valide
End Function

Private Function F16(s As String) As Double
  ' decode un mot float16 IEEE-754 big-endian (4 caracteres hexa) en valeur
  Dim b As Double, i As Long                 ' mot 16 bits, indice
  b = 0                                      ' remise a zero de l'accumulateur
  For i = 1 To 4                             ' accumulation base 16 des 4 chiffres
    b = b * 16 + InStr("0123456789abcdef", LCase$(Mid$(s, i, 1))) - 1
  Next i
  Dim sign As Long, ex As Long, mt As Double  ' signe, exposant biais 15, mantisse
  sign = Int(b / 32768#)                      ' bit 15
  ex = Int(b / 1024#) And 31                 ' bits 14..10
  mt = b - Int(b / 1024#) * 1024#            ' bits 9..0
  If ex = 0 Then                             ' denormal
    F16 = (1 - 2 * sign) * 2 ^ -14 * (mt / 1024#)
  Else                                       ' valeur normalisee
    F16 = (1 - 2 * sign) * 2 ^ (ex - 15) * (1 + mt / 1024#)
  End If
End Function

Private Function F32hex(s As String) As Double
  ' decode un mot float32 IEEE-754 big-endian (8 caracteres hexa) en valeur
  Dim b As Double, i As Long                 ' mot 32 bits, indice
  b = 0                                      ' remise a zero de l'accumulateur
  For i = 1 To 8                             ' accumulation base 16 des 8 chiffres
    b = b * 16 + InStr("0123456789abcdef", LCase$(Mid$(s, i, 1))) - 1
  Next i
  Dim sign As Long, ex As Long, mt As Double  ' signe, exposant biais 127, mantisse
  sign = Int(b / 2147483648#)                 ' bit 31
  ex = Int(b / 8388608#) And 255             ' bits 30..23
  mt = b - Int(b / 8388608#) * 8388608#      ' bits 22..0
  If ex = 0 Then                             ' denormal
    F32hex = (1 - 2 * sign) * 2 ^ -126 * (mt / 8388608#)
  Else                                       ' valeur normalisee
    F32hex = (1 - 2 * sign) * 2 ^ (ex - 127) * (1 + mt / 8388608#)
  End If
End Function

Private Function DecodeCoef(s As String, ok As Boolean) As Double
  ' decode une cellule de coefficient selon le format detecte ; ok = faux si illisible
  ok = True                                  ' optimisme par defaut
  Select Case fmtCoef
  Case "int16"                               ' entier 16 bits signe : valeur = entier / 32768
    If Not EstDecimal(s) Then ok = False: Exit Function
    DecodeCoef = Int(Val(s) + 0.5) / 32768#  ' arrondi arithmetique, puis mise a l'echelle
  Case "f16"                                 ' float16 : 4 chiffres hexa big-endian
    If Len(s) <> 4 Or Not EstHexa(s) Then ok = False: Exit Function
    DecodeCoef = F16(s)
  Case Else                                  ' float32 : 8 chiffres hexa big-endian
    If Len(s) <> 8 Or Not EstHexa(s) Then ok = False: Exit Function
    DecodeCoef = F32hex(s)
  End Select
End Function

' ============================================================================
' Lecture du CSV (robuste : commentaires, en-tete, BOM, fins de ligne mixtes)
' ============================================================================
Private Function LitLignes(chemin As String, lignes() As String) As Long
  ' lit tout le fichier et le decoupe en lignes (CRLF, LF ou CR), renvoie le nombre
  Dim n As Long, tout As String               ' numero libre, contenu integral
  n = FreeFile                                ' numero de fichier libre
  Open chemin For Binary Access Read As #n   ' lecture binaire pour maitriser les fins de ligne
  tout = Space$(LOF(n))                       ' pre-allocation a la taille du fichier
  Get #n, , tout                              ' lecture integrale
  Close #n                                    ' fermeture immediate
  If Len(tout) >= 3 Then                      ' suppression d'un eventuel BOM UTF-8 en tete
    If Asc(Mid$(tout, 1, 1)) = 239 And Asc(Mid$(tout, 2, 1)) = 187 And Asc(Mid$(tout, 3, 1)) = 191 Then
      tout = Mid$(tout, 4)                    ' BOM retire
    End If
  End If
  tout = Replace(tout, vbCrLf, vbCr)          ' normalisation CRLF -> CR
  tout = Replace(tout, vbLf, vbCr)            ' normalisation LF -> CR
  lignes = Split(tout, vbCr)                  ' decoupage en lignes
  LitLignes = UBound(lignes) + 1              ' nombre de lignes
End Function

Private Sub LitCSV(chemin As String)
  ' charge toutes les positions du CSV dans les tableaux du module
  Dim lignes() As String                      ' lignes brutes du fichier
  Dim nL As Long, i As Long, j As Long, k As Long ' nombre de lignes, indices
  Dim l As String, lc As String               ' ligne courante, version minuscule
  Dim f() As String                           ' champs de la ligne
  Dim az As Double, el As Double              ' angles convertis
  Dim ok As Boolean, doublon As Boolean        ' validite de ligne, detection de doublon
  Dim c As Double                             ' coefficient decode
  Dim nh4 As Long, nh8 As Long, nint As Long, ntot As Long ' preuves hexa 4/8, entiers, total
  nL = LitLignes(chemin, lignes)              ' lecture integrale du fichier
  fmtCoef = ""                                ' format inconnu pour l'instant
  For i = 0 To nL - 1                         ' passe 1 : metadonnees de format
    l = Trim$(lignes(i))
    If Left$(l, 1) = "#" Then                 ' ligne de commentaire
      lc = LCase$(l)
      If InStr(lc, "valeurs") > 0 Then        ' la ligne "# valeurs:" decrit l'encodage
        If InStr(lc, "entier") > 0 And InStr(lc, "16") > 0 Then
          fmtCoef = "int16"                   ' export v4.12 : entier 16 bits signe Q1.15
        ElseIf InStr(lc, "float16") > 0 Or InStr(lc, "demi") > 0 Then
          fmtCoef = "f16"                     ' export anterieur : float16 hexa
        ElseIf InStr(lc, "float32") > 0 Then
          fmtCoef = "f32"                     ' export anterieur : float32 hexa
        End If
      End If
    End If
  Next i
  If fmtCoef = "" Then                        ' pas de metadonnee : heuristique sur la 1re ligne utile
    For i = 0 To nL - 1
      l = Trim$(lignes(i))
      If Len(l) > 0 And Left$(l, 1) <> "#" And Left$(l, 2) <> "m," Then
        f = Split(l, ",")
        If UBound(f) >= 3 Then
          nh4 = 0: nh8 = 0: nint = 0: ntot = 0
          For k = 3 To UBound(f)              ' examen des cellules de coefficients
            ntot = ntot + 1
            If EstHexa(f(k)) And InStr("abcdef", LCase$(f(k))) > 0 Then ' preuve hexa : une lettre presente
              If Len(f(k)) = 4 Then nh4 = nh4 + 1
              If Len(f(k)) = 8 Then nh8 = nh8 + 1
            ElseIf EstDecimal(f(k)) Then      ' preuve d'entier 16 bits borne
              If Val(f(k)) >= -32768# And Val(f(k)) <= 32767# Then nint = nint + 1
            End If
          Next k
          If nh4 > ntot / 2 Then
            fmtCoef = "f16"                   ' majorite de mots hexa de 4 chiffres
          ElseIf nh8 > ntot / 2 Then
            fmtCoef = "f32"                   ' majorite de mots hexa de 8 chiffres
          ElseIf nint > ntot / 2 Then
            fmtCoef = "int16"                 ' majorite d'entiers 16 bits bornes
          Else
            Err.Raise 5141, , "Format des coefficients indetectable dans " & chemin
          End If
        End If
        Exit For                              ' heuristique : premiere ligne utile seulement
      End If
    Next i
  End If
  nbCoef = 0                                  ' nombre de coefficients encore inconnu
  For i = 0 To nL - 1                         ' passe 2 : premiere ligne valide pour le format
    l = Trim$(lignes(i))
    If Len(l) > 0 And Left$(l, 1) <> "#" And Left$(l, 2) <> "m," Then
      f = Split(l, ",")
      If UBound(f) >= 5 And ((UBound(f) - 2) Mod 2 = 0) Then nbCoef = (UBound(f) - 2) / 2 ' nombre pair de canaux
      If nbCoef > 0 Then Exit For
    End If
  Next i
  If nbCoef = 0 Then
    Err.Raise 5142, , "Aucune ligne de donnees exploitable (colonnes m,azimut,elevation,L...,R...)"
  End If
  ReDim posAz(0 To nL - 1)                   ' dimensions provisoires au nombre de lignes
  ReDim posEl(0 To nL - 1)
  ReDim posHL(0 To nL - 1, 0 To nbCoef - 1)
  ReDim posHR(0 To nL - 1, 0 To nbCoef - 1)
  nbPos = 0: nbSaut = 0: nbDup = 0: premSaut = ""
  For i = 0 To nL - 1                         ' passe 3 : decodage effectif des lignes
    l = Trim$(lignes(i))
    If Len(l) > 0 And Left$(l, 1) <> "#" And Left$(l, 2) <> "m," Then
      f = Split(l, ",")
      For j = 0 To UBound(f)                  ' nettoyage des espaces autour des champs
        f(j) = Trim$(f(j))
      Next j
      If UBound(f) + 1 <> 3 + 2 * nbCoef Then ' mauvais nombre de colonnes : ligne sautee
        nbSaut = nbSaut + 1
        If premSaut = "" Then premSaut = "ligne " & (i + 1) & " : " & (UBound(f) + 1) & " colonnes (attendu " & (3 + 2 * nbCoef) & ")"
      ElseIf Not EstDecimal(f(1)) Or Not EstDecimal(f(2)) Then ' angles illisibles : ligne sautee
        nbSaut = nbSaut + 1
        If premSaut = "" Then premSaut = "ligne " & (i + 1) & " : angles illisibles"
      Else
        ok = True                             ' decodage des deux canaux
        For j = 0 To nbCoef - 1
          If ok Then
            c = DecodeCoef(f(3 + j), ok)       ' canal gauche
            If ok Then posHL(nbPos, j) = c
          End If
          If ok Then
            c = DecodeCoef(f(3 + nbCoef + j), ok) ' canal droit
            If ok Then posHR(nbPos, j) = c
          End If
        Next j
        If Not ok Then                        ' coefficient illisible : ligne sautee
          nbSaut = nbSaut + 1
          If premSaut = "" Then premSaut = "ligne " & (i + 1) & " : coefficient illisible"
        Else
          az = 360# - Val(f(1))               ' azimut SOFA (antihoraire) -> FPGA (horaire)
          az = az - Int(az / 360#) * 360#     ' normalisation [0,360[ robuste
          el = Val(f(2))                      ' elevation telle quelle
          doublon = False                     ' recherche de position deja chargee
          For j = 0 To nbPos - 1
            If Abs(posAz(j) - az) < 0.01 And Abs(posEl(j) - el) <= TOL_ELEV Then doublon = True: Exit For
          Next j
          If doublon Then
            nbDup = nbDup + 1                 ' doublon ignore
          Else
            posAz(nbPos) = az                 ' position acceptee
            posEl(nbPos) = el
            nbPos = nbPos + 1
          End If
        End If
      End If
    End If
  Next i
  If nbPos = 0 Then
    Err.Raise 5143, , "Aucune position chargee depuis " & chemin
  End If
End Sub

' ============================================================================
' Detection de la grille : anneaux d'elevation et azimuts par anneau
' ============================================================================
Private Sub DetecteAnneaux(elAnneaux() As Double, nbParAnneau() As Long)
  ' remplit la liste triee des elevations presentes (tolerance TOL_ELEV) et leur nombre de positions
  Dim i As Long, r As Long, meilleur As Long   ' indices de position, d'anneau, meilleur anneau
  Dim dMin As Double, d As Double              ' distance minimale, distance courante
  Dim nA As Long                               ' nombre d'anneaux trouves
  ReDim elAnneaux(0 To 0)                      ' premier anneau vide
  nA = 0
  For i = 0 To nbPos - 1                       ' balayage des elevations par ordre d'apparition
    For r = 0 To nA - 1                        ' l'elevation colle-t-elle a un anneau existant ?
      If Abs(posEl(i) - elAnneaux(r)) <= TOL_ELEV Then Exit For
    Next r
    If r = nA Then                             ' aucune correspondance : nouvel anneau
      ReDim Preserve elAnneaux(0 To nA)
      elAnneaux(nA) = posEl(i)
      nA = nA + 1
    End If
  Next i
  For i = 0 To nA - 2                          ' tri croissant des anneaux
    For r = i + 1 To nA - 1
      If elAnneaux(r) < elAnneaux(i) Then
        d = elAnneaux(i): elAnneaux(i) = elAnneaux(r): elAnneaux(r) = d
      End If
    Next r
  Next i
  ReDim nbParAnneau(0 To nA - 1)               ' comptage des positions par anneau (plus proche)
  For i = 0 To nbPos - 1
    meilleur = 0: dMin = 1E+30
    For r = 0 To nA - 1
      d = Abs(posEl(i) - elAnneaux(r))
      If d < dMin Then dMin = d: meilleur = r
    Next r
    nbParAnneau(meilleur) = nbParAnneau(meilleur) + 1
  Next i
  ReDim Preserve elAnneaux(0 To nA - 1)        ' dimension finale exacte
End Sub

Private Sub ListeAzAnneau(el As Double, azs() As Double, nAz As Long)
  ' liste triee des azimuts FPGA [0,180] de l'anneau (miroir : au-dela de 180 deg,
  ' la position equivaut a 360-a ; le FPGA rend l'autre moitie en echangeant les oreilles)
  Dim i As Long, j As Long, a As Double, tmp As Double ' indices, azimut reduit, echange
  Dim brut() As Double, nb As Long             ' azimuts reduits bruts, nombre
  ReDim brut(0 To nbPos - 1)
  ReDim azs(0 To 0)
  nb = 0
  For i = 0 To nbPos - 1                       ' collecte des azimuts de l'anneau
    If Abs(posEl(i) - el) <= TOL_ELEV Then
      a = posAz(i) - Int(posAz(i) / 360#) * 360# ' [0,360[
      If a > 180# Then a = 360# - a            ' miroir vers la moitie stockee
      If a > 180# - 0.005 Then a = 180#        ' accrochage au pole arriere
      If a < 0.005 Then a = 0#                 ' accrochage au pole avant
      brut(nb) = a: nb = nb + 1
    End If
  Next i
  For i = 0 To nb - 2                          ' tri croissant
    For j = i + 1 To nb - 1
      If brut(j) < brut(i) Then tmp = brut(i): brut(i) = brut(j): brut(j) = tmp
    Next j
  Next i
  nAz = 0
  For i = 0 To nb - 1                          ' dedoublonnage (tolerance 0.005 deg)
    ' attention : VBA n'evalue pas Or en court-circuit ; ne jamais indexer
    ' azs(nAz - 1) tant que nAz = 0 (sinon erreur 9, indice hors limites)
    If nAz = 0 Then
      nAz = nAz + 1
      ReDim Preserve azs(0 To 0)               ' premier azimut accepte
      azs(0) = brut(i)
    ElseIf Abs(brut(i) - azs(nAz - 1)) > 0.005 Then
      nAz = nAz + 1
      ReDim Preserve azs(0 To nAz - 1)         ' extension progressive
      azs(nAz - 1) = brut(i)
    End If
  Next i
End Sub

Private Sub RemplitAnneau(el As Double, polaire As Boolean, azs() As Double, noms() As String, nAz As Long)
  ' prepare un anneau : pole detecte, liste d'azimuts (anneau polaire force a 90 deg)
  ' et noms VHDL uniques (repli sur les decimales en cas de collision)
  Dim j As Long, k As Long, dec As Long        ' indice d'azimut, indice de test, decimales
  Dim s As String, collision As Boolean         ' nom candidat, collision detectee
  polaire = (Abs(Abs(el) - 90#) <= TOL_ELEV)   ' anneau reduit a un point (|elevation| ~ 90 deg) ?
  If polaire Then
    ReDim azs(0 To 0): azs(0) = 90#: nAz = 1   ' azimut conventionnel unique
  Else
    ListeAzAnneau el, azs, nAz                 ' liste reelle de l'anneau
  End If
  If nAz = 0 Then
    Err.Raise 5145, , "Aucune position du CSV a l'elevation " & el & " deg (anneau vide)"
  End If
  For dec = 0 To 2                             ' arrondi croissant : entier, 1 decimale, 2 decimales
    ReDim noms(0 To nAz - 1)
    collision = False
    For j = 0 To nAz - 1                       ' construction des noms a "dec" decimales pres
      If dec = 0 Then
        s = CStr(Int(azs(j) + 0.5))            ' arrondi arithmetique a l'unite
      ElseIf dec = 1 Then
        k = Int(azs(j) * 10# + 0.5)            ' arrondi au dixieme, sans dependre de la locale
        s = CStr(Int(k / 10)) & "_" & CStr(k Mod 10)
      Else
        k = Int(azs(j) * 100# + 0.5)           ' arrondi au centieme, sans dependre de la locale
        s = CStr(Int(k / 100)) & "_" & Right$("0" & CStr(k Mod 100), 2)
      End If
      noms(j) = s
      For k = 0 To j - 1                       ' test d'unicite dans l'anneau
        If noms(k) = s Then collision = True
      Next k
    Next j
    If Not collision Then Exit Sub             ' noms uniques : travail termine
  Next dec
  Err.Raise 5144, , "Collision de noms d'azimuts a l'elevation " & el & " deg"
End Sub

' ============================================================================
' Interpolation bilineaire (identique a la reference validee)
' ============================================================================
Private Function InterpAnneau(elev As Double, az As Double, hL() As Double, hR() As Double) As Boolean
  ' interpolation lineaire en azimut dans l'anneau (enroulement 360 deg)
  Dim i As Long, n As Long, dl As Double        ' indice, compte, ecart angulaire
  Dim iPrev As Long, iNext As Long              ' voisins encadrants
  Dim dPrev As Double, dNext As Double, w As Double ' distances aux voisins, poids
  iPrev = -1: iNext = -1: dPrev = -1E+18: dNext = 1E+18
  n = 0
  For i = 0 To nbPos - 1                        ' positions de l'anneau (tolerance TOL_ELEV)
    If Abs(posEl(i) - elev) <= TOL_ELEV Then
      n = n + 1
      dl = az - posAz(i)                        ' ecart angulaire brut
      If dl > 180# Then dl = dl - 360#          ' ramene dans [-180,180]
      If dl < -180# Then dl = dl + 360#
      If dl >= 0# And dl < dNext Then dNext = dl: iNext = i ' voisin suivant le plus proche
      If dl <= 0# And dl > dPrev Then dPrev = dl: iPrev = i ' voisin precedent le plus proche
    End If
  Next i
  If n = 0 Then InterpAnneau = False: Exit Function ' anneau absent
  If iNext = -1 Then                            ' enroulement : personne devant, on repasse par +360
    For i = 0 To nbPos - 1
      If Abs(posEl(i) - elev) <= TOL_ELEV Then
        dl = az - posAz(i) + 360#
        If dl < dNext Then dNext = dl: iNext = i
      End If
    Next i
  End If
  If iPrev = -1 Then                            ' enroulement : personne derriere, on repasse par -360
    For i = 0 To nbPos - 1
      If Abs(posEl(i) - elev) <= TOL_ELEV Then
        dl = az - posAz(i) - 360#
        If dl > dPrev Then dPrev = dl: iPrev = i
      End If
    Next i
  End If
  If iNext = iPrev Or dNext = dPrev Then        ' position exacte ou anneau a un point
    w = 0#
  Else
    w = -dPrev / (dNext - dPrev)                ' poids vers le voisin suivant
  End If
  For i = 0 To nbCoef - 1                       ' interpolation des deux canaux
    hL(i) = posHL(iPrev, i) + w * (posHL(iNext, i) - posHL(iPrev, i))
    hR(i) = posHR(iPrev, i) + w * (posHR(iNext, i) - posHR(iPrev, i))
  Next i
  InterpAnneau = True
End Function

Private Sub InterpHRIR(az As Double, elev As Double, hL() As Double, hR() As Double)
  ' interpolation bilineaire : azimut dans chaque anneau encadrant, puis elevation
  Dim i As Long, e0 As Double, e1 As Double, w As Double ' indice, anneaux bas/haut, poids
  Dim aL0() As Double, aR0() As Double, aL1() As Double, aR1() As Double ' tampons des deux anneaux
  ReDim aL0(0 To nbCoef - 1): ReDim aR0(0 To nbCoef - 1)
  ReDim aL1(0 To nbCoef - 1): ReDim aR1(0 To nbCoef - 1)
  e0 = -1000#: e1 = 1000#                       ' sentinelles hors domaine
  For i = 0 To nbPos - 1                        ' recherche des elevations encadrantes reelles
    If posEl(i) <= elev And posEl(i) > e0 Then e0 = posEl(i)
    If posEl(i) >= elev And posEl(i) < e1 Then e1 = posEl(i)
  Next i
  If e0 < -999# Then e0 = e1                    ' clamp aux bornes si elev hors grille
  If e1 > 999# Then e1 = e0
  InterpAnneau e0, az, aL0, aR0                  ' anneau inferieur (ou le seul)
  InterpAnneau e1, az, aL1, aR1                  ' anneau superieur (ou le meme)
  If e1 = e0 Then w = 0# Else w = (elev - e0) / (e1 - e0) ' poids vertical
  For i = 0 To nbCoef - 1                       ' melange des deux anneaux
    hL(i) = aL0(i) + w * (aL1(i) - aL0(i))
    hR(i) = aR0(i) + w * (aR1(i) - aR0(i))
  Next i
End Sub

' ============================================================================
' Quantification et noms
' ============================================================================
Private Function Q15(v As Double) As String
  ' quantifie v en Q1.15 et retourne l'hexadecimal 16 bits en complement a deux
  Dim x As Long                                 ' valeur entiere quantifiee
  x = Int(v * 32768# + 0.5)                     ' mise a l'echelle avec arrondi arithmetique
  If x > 32767 Then x = 32767                   ' saturation haute
  If x < -32768 Then x = -32768                 ' saturation basse
  If x < 0 Then x = x + 65536                   ' complement a deux
  Q15 = "X""" & Right$("0000" & Hex$(x), 4) & """" ' format sur 4 chiffres hexa
End Function

Private Function TagAnneau(el As Double) As String
  ' nom d'anneau VHDL : -40 -> "M40", 0 -> "0", 12.5 -> "P12_50" (2 decimales, style azimuts)
  Dim a As Double, s As String, k As Long    ' valeur absolue, nom du niveau, centiemes
  a = Abs(el)
  If a < 0.05 Then
    TagAnneau = "0"                          ' plan horizontal
  Else
    If Abs(Int(el + 0.5) - el) < 0.005 Then   ' elevation quasi entiere
      s = CStr(Abs(Int(el + 0.5)))            ' nom sans decimales
    Else                                      ' elevation fractionnaire : 2 decimales
      k = Int(a * 100# + 0.5)                 ' arrondi au centieme, sans dependre de la locale
      s = CStr(Int(k / 100)) & "_" & Right$("0" & CStr(k Mod 100), 2)
    End If
    If el < -0.05 Then
      TagAnneau = "M" & s                     ' elevation negative
    Else
      TagAnneau = "P" & s                     ' elevation positive
    End If
  End If
End Function

' ============================================================================
' Generation des fichiers VHDL
' ============================================================================
Public Sub GenererPkgCoeffs()
  ' point d'entree : lit le CSV, analyse la grille, genere pkg_coeffs.vhd et l'extrait son3d
  Dim cheminCsv As String, cheminVhd As String, cheminSon3d As String ' chemins demandes
  Dim elAnneaux() As Double, nbParAnneau() As Long                ' grille detectee
  Dim nA As Long, r As Long, k As Long, j As Long, i As Long       ' nombre d'anneaux, indices
  Dim e As Double                                ' variable d'echange
  Dim defaut As String, sel As String, champs() As String         ' selection d'anneaux
  Dim selEl() As Double, nSel As Long            ' elevations retenues
  Dim polaire As Boolean                          ' anneau polaire courant
  Dim azs() As Double, noms() As String, nAz As Long              ' anneau courant
  Dim hL() As Double, hR() As Double              ' HRIR interpole
  Dim nbVec As Long, maxCnt As Long, nbVecA As Long ' compteurs de vecteurs et taille max
  Dim s As String, nomVec As String              ' chaine de travail, nom de vecteur
  Dim items() As String, nIt As Long              ' entrees de l'agregat courant
  Dim nFic As Long                               ' numero de fichier libre
  Dim sature As Long                             ' compte de saturations Q1.15 (diagnostic)

  cheminCsv = InputBox("Chemin du fichier CSV exporte :", "Generation pkg_coeffs", CHEMIN_CSV_DEFAUT)
  If cheminCsv = "" Then Exit Sub                ' abandon utilisateur
  cheminVhd = InputBox("Fichier pkg_coeffs.vhd a generer :", "Generation pkg_coeffs", CHEMIN_VHD_DEFAUT)
  If cheminVhd = "" Then Exit Sub
  cheminSon3d = InputBox("Fichier extrait maj_pkg_son3d.vhd a generer :", "Generation pkg_coeffs", CHEMIN_SON3D_DEFAUT)
  If cheminSon3d = "" Then Exit Sub

  On Error GoTo ErreurLecture                    ' CSV absent, illisible ou incoherent
  LitCSV cheminCsv
  DetecteAnneaux elAnneaux, nbParAnneau          ' grille reelle du fichier
  nA = UBound(elAnneaux) + 1
  On Error GoTo 0
  defaut = ""
  For r = 0 To nA - 1                            ' proposition par defaut : tous les anneaux detectes
    If defaut <> "" Then defaut = defaut & ","
    defaut = defaut & Trim$(Str$(elAnneaux(r)))
  Next r
  sel = InputBox("Anneaux d'elevation a generer (deg, separes par des virgules)." & vbCrLf & _
    "Detectes dans le CSV : " & defaut & vbCrLf & _
    "Laissez tel quel pour tous les generer, ou reduisez la liste (ex. -40,0,60).", _
    "Generation pkg_coeffs", defaut)
  If sel = "" Then sel = defaut                   ' validation directe = tous les anneaux
  champs = Split(Replace(Replace(sel, ";", ","), " ", ""), ",")
  nSel = 0: ReDim selEl(0 To UBound(champs))
  For r = 0 To UBound(champs)                    ' analyse de la selection
    If champs(r) <> "" And EstDecimal(champs(r)) Then
      selEl(nSel) = Val(champs(r)): nSel = nSel + 1
    End If
  Next r
  If nSel = 0 Then
    MsgBox "Selection d'anneaux illisible.", vbCritical
    Exit Sub
  End If
  For r = 0 To nSel - 2                          ' tri croissant des elevations retenues
    For k = r + 1 To nSel - 1
      If selEl(k) < selEl(r) Then
        e = selEl(r): selEl(r) = selEl(k): selEl(k) = e
      End If
    Next k
  Next r
  For r = 1 To nSel - 1                           ' dedoublonnage de la selection
    If Abs(selEl(r) - selEl(r - 1)) <= TOL_ELEV Then
      For k = r To nSel - 2: selEl(k) = selEl(k + 1): Next k
      nSel = nSel - 1: r = r - 1
    End If
  Next r
  k = 0                                           ' validation : chaque elevation demandee
  s = ""                                          ' doit correspondre a un anneau du CSV
  For r = 0 To nSel - 1
    j = 0                                         ' anneau correspondant trouve ?
    For i = 0 To nA - 1
      If Abs(selEl(r) - elAnneaux(i)) <= TOL_ELEV Then j = 1: Exit For
    Next i
    If j = 1 Then
      selEl(k) = selEl(r): k = k + 1              ' elevation valide, on la garde
    Else
      s = s & IIf(s <> "", ", ", "") & Trim$(Str$(selEl(r)))
    End If
  Next r
  If s <> "" Then MsgBox "Elevations absentes du CSV, anneaux ignores : " & s, vbExclamation
  nSel = k
  If nSel = 0 Then
    MsgBox "Aucune elevation demandee ne correspond au CSV.", vbCritical
    Exit Sub
  End If

  On Error GoTo ErreurFichier                     ' ecriture impossible (chemin, droits, disque)
  nbVec = 0: maxCnt = 0
  For r = 0 To nSel - 1                           ' budget : vecteurs par anneau et taille max
    RemplitAnneau selEl(r), polaire, azs, noms, nAz
    For j = 0 To nAz - 1                          ' memes conditions que la generation
      If nAz = 1 Or azs(j) = 0# Or Abs(azs(j) - 180#) < 1E-09 Then
        nbVecA = 1                                ' vecteur partage (plan median ou anneau a un point)
      Else
        nbVecA = 2                                ' vecteurs gauche et droit distincts
      End If
      nbVec = nbVec + nbVecA
    Next j
    If 2 * nAz > maxCnt Then maxCnt = 2 * nAz     ' taille de t_azimuth (bourrage compris)
  Next r
  If nbVec > NB_VECT_MAX Then                     ' garde-fou memoire
    MsgBox "Budget depasse : " & nbVec & " vecteurs (max " & NB_VECT_MAX & ")." & vbCrLf & _
      "Reduisez les anneaux (ex. -40,0,60) ou exportez un CSV a grille plus espacee.", vbExclamation
    Close
    Exit Sub
  End If

  ' ---------- generation de pkg_coeffs.vhd ----------
  nFic = FreeFile
  Open cheminVhd For Output As #nFic
  Print #nFic, "library ieee;"
  Print #nFic, "  use ieee.std_logic_1164.all;"
  Print #nFic, "  use ieee.std_logic_unsigned.all;"
  Print #nFic, ""
  Print #nFic, "package pkg_coeffs is"
  Print #nFic, ""
  Print #nFic, "  constant C_NB_COEF : integer := " & nbCoef & "; -- nombre de coefficients par angle"
  Print #nFic, "  type tab_" & nbCoef & "_16_typ is array(C_NB_COEF-1 downto 0) of std_logic_vector(15 downto 0);"
  Print #nFic, ""
  s = "  constant C_AZIMUTH_NULL : tab_" & nbCoef & "_16_typ :=("
  For i = 0 To nbCoef - 1                        ' vecteur nul : bourrage des anneaux plus petits
    s = s & IIf(i > 0, ",", "") & "X""0000"""
  Next i
  Print #nFic, s & ");"
  For r = 0 To nSel - 1                           ' un bloc de constantes par anneau
    RemplitAnneau selEl(r), polaire, azs, noms, nAz ' liste et noms (identiques au budget)
    Print #nFic, ""
    Print #nFic, "  -- ELEVATION " & Trim$(Str$(selEl(r))) & " deg (" & nAz & " azimuts en demi-plan)"
    ReDim hL(0 To nbCoef - 1): ReDim hR(0 To nbCoef - 1)
    For j = 0 To nAz - 1                          ' chaque azimut de l'anneau
      InterpHRIR azs(j), selEl(r), hL, hR         ' HRIR interpole a (azimut, elevation)
      If nAz = 1 Or azs(j) = 0# Or Abs(azs(j) - 180#) < 1E-09 Then
        s = "  constant C_LR_COEF_" & noms(j) & "_ELV_" & TagAnneau(selEl(r)) & " : tab_" & nbCoef & "_16_typ :=("
        For i = 0 To nbCoef - 1                   ' plan median ou point unique : vecteur partage
          If Abs(hL(i)) > 1# Or Abs(hR(i)) > 1# Then sature = sature + 1
          s = s & IIf(i > 0, ",", "") & Q15((hL(i) + hR(i)) / 2#)
        Next i
        Print #nFic, s & ");"
      Else
        s = "  constant C_LEFT_COEF_" & noms(j) & "_ELV_" & TagAnneau(selEl(r)) & " : tab_" & nbCoef & "_16_typ :=("
        For i = 0 To nbCoef - 1                   ' oreille gauche pour cet azimut
          If Abs(hL(i)) > 1# Then sature = sature + 1
          s = s & IIf(i > 0, ",", "") & Q15(hL(i))
        Next i
        Print #nFic, s & ");"
        s = "  constant C_RIGHT_COEF_" & noms(j) & "_ELV_" & TagAnneau(selEl(r)) & " : tab_" & nbCoef & "_16_typ :=("
        For i = 0 To nbCoef - 1                   ' oreille droite : le FPGA la lit a l'azimut miroir
          If Abs(hR(i)) > 1# Then sature = sature + 1
          s = s & IIf(i > 0, ",", "") & Q15(hR(i))
        Next i
        Print #nFic, s & ");"
      End If
    Next j
  Next r
  Print #nFic, ""
  Print #nFic, "end package pkg_coeffs;"
  Close #nFic

  ' ---------- generation de l'extrait pour pkg_son3d.vhd ----------
  nFic = FreeFile
  Open cheminSon3d For Output As #nFic
  Print #nFic, "-- Extrait a recopier dans pkg_son3d.vhd (genere par M_GenPkgCoeffs, " & Format$(Date, "yyyy-mm-dd") & ")"
  Print #nFic, "-- Dimensionner t_azimuth sur le plus grand C_NB_AZIMUTH_x ci-dessous (" & maxCnt & " entrees)."
  Print #nFic, "constant C_NB_ELEVATION : integer := " & nSel & ";"
  For r = 0 To nSel - 1                          ' taille (bourree) commune de chaque anneau
    RemplitAnneau selEl(r), polaire, azs, noms, nAz
    nbVecA = 0
    For j = 0 To nAz - 1                         ' vecteurs utiles de l'anneau (hors bourrage)
      If nAz = 1 Or azs(j) = 0# Or Abs(azs(j) - 180#) < 1E-09 Then nbVecA = nbVecA + 1 Else nbVecA = nbVecA + 2
    Next j
    Print #nFic, "constant C_NB_AZIMUTH_" & TagAnneau(selEl(r)) & " : integer := " & maxCnt & "; -- dont " & (maxCnt - nbVecA) & " bourrages C_AZIMUTH_NULL"
  Next r
  For r = 0 To nSel - 1                          ' agregat de chaque anneau
    RemplitAnneau selEl(r), polaire, azs, noms, nAz
    Print #nFic, ""
    Print #nFic, "constant C_AZIMUTH_ELV_" & TagAnneau(selEl(r)) & " : t_azimuth :=("
    ReDim items(0 To maxCnt - 1)                 ' ordre attendu : LR0, LEFT croissants, LR180, RIGHT decroissants
    nIt = 0
    If nAz > 1 And azs(0) = 0# Then              ' pole avant partage, en tete
      items(nIt) = "  C_LR_COEF_0_ELV_" & TagAnneau(selEl(r)): nIt = nIt + 1
    End If
    For j = 0 To nAz - 1                         ' vecteurs gauches par azimut croissant
      If nAz > 1 And azs(j) <> 0# And Abs(azs(j) - 180#) > 1E-09 Then
        items(nIt) = "  C_LEFT_COEF_" & noms(j) & "_ELV_" & TagAnneau(selEl(r)): nIt = nIt + 1
      End If
    Next j
    If nAz > 1 Then                             ' VBA : And sans court-circuit, ne jamais
      If Abs(azs(nAz - 1) - 180#) < 1E-09 Then  ' indexer azs(nAz - 1) avant ce test
        items(nIt) = "  C_LR_COEF_180_ELV_" & TagAnneau(selEl(r)): nIt = nIt + 1
      End If
    End If
    For j = nAz - 1 To 0 Step -1                  ' vecteurs droits par azimut decroissant
      If nAz > 1 And azs(j) <> 0# And Abs(azs(j) - 180#) > 1E-09 Then
        items(nIt) = "  C_RIGHT_COEF_" & noms(j) & "_ELV_" & TagAnneau(selEl(r)): nIt = nIt + 1
      End If
    Next j
    If nAz = 1 Then                               ' anneau a un point (pole ou autre) : vecteur unique en fin
      items(nIt) = "  C_LR_COEF_" & noms(0) & "_ELV_" & TagAnneau(selEl(r)): nIt = nIt + 1
    End If
    For j = nIt To maxCnt - 1                     ' bourrage des entrees inutilisees
      items(j) = "  C_AZIMUTH_NULL"
    Next j
    For j = 0 To maxCnt - 1                       ' ecriture une entree par ligne
      If j < maxCnt - 1 Then
        Print #nFic, items(j) & ","
      Else
        Print #nFic, items(j)
      End If
    Next j
    Print #nFic, ");"
  Next r
  Print #nFic, ""
  Print #nFic, "constant C_ELEV_AZIMUTH : t_elevation_typ :=("
  For r = 0 To nSel - 1                           ' anneaux par elevation croissante
    If r < nSel - 1 Then
      Print #nFic, "  C_AZIMUTH_ELV_" & TagAnneau(selEl(r)) & ","
    Else
      Print #nFic, "  C_AZIMUTH_ELV_" & TagAnneau(selEl(r))
    End If
  Next r
  Print #nFic, ");"
  Close #nFic

  ' ---------- bilan ----------
  s = "Generation terminee." & vbCrLf & vbCrLf & _
    "Positions CSV : " & nbPos & " (" & nbCoef & " coefficients/canal, format " & fmtCoef & ")" & vbCrLf & _
    "Anneaux generes : " & nSel & " ; vecteurs : " & nbVec & vbCrLf & _
    "Memoire : " & nbVec * nbCoef * 16 & " bits = " & Int(nbVec * nbCoef * 16 / 8192) & " Kio, " & _
    Int((nbVec * nbCoef * 16 + 36863) / 36864) & " blocs BRAM36" & vbCrLf & vbCrLf
  If nbSaut > 0 Or nbDup > 0 Then
    s = s & "Lignes sautees : " & nbSaut & IIf(premSaut <> "", " (premiere : " & premSaut & ")", "") & _
      IIf(nbDup > 0, " ; doublons ignores : " & nbDup, "") & vbCrLf
  End If
  If sature > 0 Then s = s & "Valeurs saturees en Q1.15 : " & sature & vbCrLf
  If nbCoef <> 128 Then s = s & "Attention : pkg_son3d.vhd attend tab_128_16_typ (C_NB_COEF = 128) ; adapter les types." & vbCrLf
  s = s & vbCrLf & "Recopier l'extrait de " & cheminSon3d & " dans pkg_son3d.vhd."
  MsgBox s, vbInformation
  Exit Sub

ErreurLecture:
  MsgBox "Erreur de lecture du CSV : " & Err.Description, vbCritical
  Exit Sub

ErreurFichier:
  Close
  MsgBox "Erreur d'ecriture des fichiers VHDL : " & Err.Description, vbCritical
End Sub
