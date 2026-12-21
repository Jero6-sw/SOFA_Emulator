Attribute VB_Name = "M_GenPkgCoeffs"
Option Explicit
' ============================================================================
' Module M_GenPkgCoeffs : convertit l'export CSV du Spatialiseur binaural SOFA
' vers le package pkg_coeffs.vhd du FPGA (HRIR completes en Q1.15, 16 bits).
' Documentation : mirroring_coefs.md (racine du depot) et README.md du dossier.
' Convention azimut FPGA : 0 deg = avant, positif HORAIRE (vers la droite),
' 0..180 = moitie stockee ; l'autre moitie est rendue par miroir (echange
' des index oreille gauche/droite, cf. dossier vhdl / pkg_sel_coeffs.vhd).
' Par defaut : pas 15 deg, anneaux -40/0/+60, poles partages => 72 vecteurs
' de 128 coefficients.
' ============================================================================

' ----------------------------- parametres reglables ------------------------
Private Const PAS_AZ_DEG As Long = 15            ' pas azimutal des positions stockees (deg)
Private Const NB_VECT_MAX As Long = 72            ' budget : nombre total de vecteurs de 128 coeff
Private Const PARTAGE_LR_POLES As Boolean = True  ' vrai = C_LR_COEF_0/180 uniques (L et R moyennes)
Private Const CHEMIN_CSV_DEFAUT As String = "C:\SOFA\hrir_complet_HUTUBS_pp1_egalise_dist25pc_826positions_128coef_32000Hz_float16_hex.csv"
Private Const CHEMIN_VHD_DEFAUT As String = "C:\SOFA\pkg_coeffs.vhd"
Private Const CHEMIN_SON3D_DEFAUT As String = "C:\SOFA\maj_pkg_son3d.vhd"

' ----------------------------- donnees chargees du CSV ----------------------
Private nbPos As Long                             ' nombre de positions lues
Private posAz() As Double                         ' azimut SOFA normalise [0,360) (antihoraire, 90 = gauche)
Private posEl() As Double                         ' elevation en degres
Private posHL() As Double                         ' HRIR oreille gauche (128 echantillons)
Private posHR() As Double                         ' HRIR oreille droite (128 echantillons)

Private Function F16(ByVal s As String) As Double
  ' decode un mot float16 IEEE-754 big-endian donne en 4 caracteres hexa
  Dim b As Long, i As Long                        ' mot 16 bits non signe, curseur
  b = 0                                           ' remise a zero de l'accumulateur
  For i = 1 To 4                                  ' accumulation base 16 sans ambiguite de signe
    b = b * 16 + InStr("0123456789ABCDEF", UCase$(Mid$(s, i, 1))) - 1
  Next i
  Dim sgn As Long, ex As Long, mt As Long         ' signe, exposant, mantisse
  sgn = b \ 32768                                 ' bit 15
  ex = (b \ 1024) And 31                          ' bits 14..10 (biais 15)
  mt = b And 1023                                 ' bits 9..0
  If ex = 0 Then
    F16 = (1 - 2 * sgn) * 2 ^ -14 * (mt / 1024)   ' valeur denormalisee
  Else
    F16 = (1 - 2 * sgn) * 2 ^ (ex - 15) * (1 + mt / 1024)  ' valeur normalisee
  End If
End Function

Private Sub LireCSV(ByVal chemin As String)
  ' charge en memoire toutes les positions du CSV (lignes # ignorees)
  Dim ligne As String, f() As String, i As Long   ' ligne courante, champs, indice
  nbPos = 0                                       ' aucune position lue pour l'instant
  ReDim posAz(0 To 2000): ReDim posEl(0 To 2000)  ' reservation des tableaux
  ReDim posHL(0 To 2000, 0 To 127)                ' HRIR gauche
  ReDim posHR(0 To 2000, 0 To 127)                ' HRIR droite
  Open chemin For Input As #1                     ' ouverture du fichier texte
  Do While Not EOF(1)                             ' lecture jusqu'a la fin
    Line Input #1, ligne                          ' une ligne entiere
    If Len(ligne) > 0 And Left$(ligne, 1) <> "#" Then  ' on saute en-tetes et lignes vides
      f = Split(ligne, ",")                       ' decoupage des champs
      If UBound(f) >= 258 And IsNumeric(f(1)) Then     ' ligne de donnees valide
        posAz(nbPos) = ((Val(f(1)) Mod 360) + 360) Mod 360  ' azimut normalise [0,360)
        posEl(nbPos) = Val(f(2))                  ' elevation
        For i = 0 To 127                          ' decodage des 128 coefficients
          posHL(nbPos, i) = F16(f(3 + i))         ' canal 1 = oreille gauche
          posHR(nbPos, i) = F16(f(131 + i))       ' canal 2 = oreille droite
        Next i
        nbPos = nbPos + 1                         ' position suivante
      End If
    End If
  Loop
  Close #1                                        ' fermeture du fichier
End Sub

Private Sub InterpAnneau(ByVal elev As Double, ByVal az As Double, ByRef hL() As Double, ByRef hR() As Double)
  ' interpolation lineaire en azimut dans l'anneau d'elevation donne (enroulement 360)
  Dim i As Long, n As Long                        ' indice, nombre de positions de l'anneau
  Dim idx() As Long                               ' indices des positions de l'anneau
  ReDim idx(0 To nbPos - 1)                       ' reservation
  n = 0                                           ' aucune position pour l'instant
  For i = 0 To nbPos - 1                          ' collecte des positions de l'anneau
    If posEl(i) = elev Then idx(n) = i: n = n + 1 ' elevation correspondante
  Next i
  If n = 0 Then Exit Sub                          ' anneau absent (cas defensif)
  Dim dl As Double, iPrev As Long, iNext As Long  ' ecart angulaire, voisins encadrants
  Dim dPrev As Double, dNext As Double            ' distances aux voisins
  iPrev = -1: iNext = -1: dPrev = -1E+18: dNext = 1E+18  ' initialisations
  For i = 0 To n - 1                              ' recherche des deux voisins azimutaux
    dl = az - posAz(idx(i))                       ' ecart brut
    If dl > 180 Then dl = dl - 360                ' ramene dans [-180,+180]
    If dl < -180 Then dl = dl + 360               ' idem par le bas
    If dl >= 0 And dl < dNext Then dNext = dl: iNext = idx(i)  ' voisin suivant le plus proche
    If dl <= 0 And dl > dPrev Then dPrev = dl: iPrev = idx(i)  ' voisin precedent le plus proche
  Next i
  If iNext = -1 Then                              ' enroulement apres le dernier azimut
    For i = 0 To n - 1                           ' deuxieme passe avec +360
      dl = az - posAz(idx(i)) + 360               ' ecart avec report de tour
      If dl < dNext Then dNext = dl: iNext = idx(i)  ' meilleur candidat
    Next i
  End If
  If iPrev = -1 Then                              ' enroulement avant le premier azimut
    For i = 0 To n - 1                            ' deuxieme passe avec -360
      dl = az - posAz(idx(i)) - 360                ' ecart avec report de tour
      If dl > dPrev Then dPrev = dl: iPrev = idx(i)  ' meilleur candidat
    Next i
  End If
  Dim w As Double                                 ' poids d'interpolation (0..1)
  If iNext = iPrev Or dNext = dPrev Then
    w = 0                                         ' position exacte ou anneau reduit a un point
  Else
    w = -dPrev / (dNext - dPrev)                  ' poids vers le voisin suivant
  End If
  For i = 0 To 127                                ' interpolation des deux canaux
    hL(i) = posHL(iPrev, i) + w * (posHL(iNext, i) - posHL(iPrev, i))  ' oreille gauche
    hR(i) = posHR(iPrev, i) + w * (posHR(iNext, i) - posHR(iPrev, i))  ' oreille droite
  Next i
End Sub

Private Sub InterpHRIR(ByVal azSofa As Double, ByVal elev As Double, ByRef hL() As Double, ByRef hR() As Double)
  ' interpole bilineairement la HRIR a (azSofa, elev) : azimut puis elevation
  Dim e0 As Double, e1 As Double, i As Long, w As Double  ' anneaux encadrants, indice, poids
  Dim aL0() As Double, aR0() As Double           ' HRIR interpolee sur l'anneau bas
  Dim aL1() As Double, aR1() As Double           ' HRIR interpolee sur l'anneau haut
  ReDim aL0(0 To 127): ReDim aR0(0 To 127)       ' reservations
  ReDim aL1(0 To 127): ReDim aR1(0 To 127)       ' reservations
  e0 = -1000: e1 = 1000                          ' sentinelles
  For i = 0 To nbPos - 1                         ' recherche des elevations encadrantes
    If posEl(i) <= elev And posEl(i) > e0 Then e0 = posEl(i)  ' plus grande en dessous
    If posEl(i) >= elev And posEl(i) < e1 Then e1 = posEl(i)  ' plus petite au-dessus
  Next i
  If e0 < -999 Then e0 = e1                      ' cible sous la grille : anneau le plus bas
  If e1 > 999 Then e1 = e0                       ' cible au-dessus : anneau le plus haut
  InterpAnneau e0, azSofa, aL0, aR0              ' interpolation azimutale anneau bas
  InterpAnneau e1, azSofa, aL1, aR1              ' interpolation azimutale anneau haut
  If e1 = e0 Then w = 0 Else w = (elev - e0) / (e1 - e0)  ' poids elevationnel
  For i = 0 To 127                               ' melange elevationnel des deux canaux
    hL(i) = aL0(i) + w * (aL1(i) - aL0(i))        ' oreille gauche
    hR(i) = aR0(i) + w * (aR1(i) - aR0(i))       ' oreille droite
  Next i
End Sub

Private Function Q15(ByVal v As Double) As String
  ' quantifie v en Q1.15 et retourne l'hexa 16 bits en complement a deux
  Dim x As Long                                   ' valeur entiere quantifiee
  x = CLng(v * 32768#)                            ' mise a l'echelle et arrondi
  If x > 32767 Then x = 32767                     ' saturation haute
  If x < -32768 Then x = -32768                   ' saturation basse
  If x < 0 Then x = x + 65536                     ' conversion en complement a deux
  Q15 = Right$("0000" & Hex$(x), 4)               ' format sur 4 chiffres hexa
End Function

Public Sub GenererPkgCoeffs()
  ' point d'entree : lit le CSV, genere pkg_coeffs.vhd et l'extrait pour pkg_son3d
  Dim cheminCsv As String, cheminVhd As String, cheminS3d As String  ' chemins demandes
  Dim tagAnneau() As String, elevAnneau() As Double                    ' anneaux cibles
  Dim k As Long, a As Long, i As Long, nbVec As Long                   ' boucles et compteur
  Dim hL() As Double, hR() As Double                                   ' HRIR cible interpolee
  Dim s As String                                                      ' ligne en construction

  cheminCsv = InputBox("Chemin du fichier CSV exporte :", "Generation pkg_coeffs", CHEMIN_CSV_DEFAUT)
  If cheminCsv = "" Then Exit Sub                  ' abandon utilisateur
  cheminVhd = InputBox("Fichier pkg_coeffs.vhd a generer :", "Generation pkg_coeffs", CHEMIN_VHD_DEFAUT)
  cheminS3d = InputBox("Fichier extrait pkg_son3d a generer :", "Generation pkg_coeffs", CHEMIN_SON3D_DEFAUT)

  ReDim tagAnneau(0 To 2): ReDim elevAnneau(0 To 2)  ' definition des 3 anneaux cibles
  tagAnneau(0) = "M40": elevAnneau(0) = -40       ' anneau bas (meme tag que le fichier actuel)
  tagAnneau(1) = "0": elevAnneau(1) = 0           ' anneau median
  tagAnneau(2) = "P60": elevAnneau(2) = 60        ' anneau haut

  LireCSV cheminCsv                                ' chargement des 826 positions
  If nbPos = 0 Then MsgBox "Aucune position lue : verifier le CSV.", vbCritical: Exit Sub

  nbVec = 0                                        ' controle du budget de vecteurs
  For k = 0 To UBound(tagAnneau)                   ' pour chaque anneau
    For a = 0 To 180 Step PAS_AZ_DEG               ' pour chaque azimut stocke
      If (a = 0 Or a = 180) And PARTAGE_LR_POLES Then nbVec = nbVec + 1 Else nbVec = nbVec + 2
    Next a                                         ' poles partages : 1 vecteur, sinon 2
  Next k
  If nbVec > NB_VECT_MAX Then                      ' budget depasse : on refuse
    MsgBox "Budget depasse : " & nbVec & " vecteurs > " & NB_VECT_MAX & "." & vbCrLf & _
           "Augmenter PAS_AZ_DEG ou retirer un anneau.", vbExclamation
    Exit Sub                                       ' arret propre
  End If

  ReDim hL(0 To 127): ReDim hR(0 To 127)           ' buffers de travail
  Open cheminVhd For Output As #2                  ' fichier pkg_coeffs.vhd
  Print #2, "library ieee;"                        ' entete du package
  Print #2, "  use ieee.std_logic_1164.all;"       ' types logiques
  Print #2, "  use ieee.std_logic_unsigned.all;"   ' comparaisons non signees (style existant)
  Print #2, ""                                     ' ligne vide
  Print #2, "package pkg_coeffs is"                ' declaration du package
  Print #2, ""                                     ' ligne vide
  Print #2, "  constant C_NB_COEF : integer := 128; -- number of coefficient for an angle"
  Print #2, "  type tab_128_16_typ is array(C_NB_COEF-1 downto 0) of std_logic_vector(15 downto 0);"
  s = "  constant C_AZIMUTH_NULL : tab_128_16_typ :=("  ' vecteur nul de compatibilite
  For i = 0 To 127                                 ' 128 zeros
    s = s & "X""0000""" & IIf(i < 127, ",", "")    ' valeur nulle
  Next i
  Print #2, s & ");"                               ' fin du vecteur nul
  For k = 0 To UBound(tagAnneau)                   ' generation des 3 anneaux
    Print #2, ""                                   ' ligne vide de separation
    Print #2, "  -- ELEVATION " & elevAnneau(k) & " degres"  ' commentaire d'anneau
    For a = 0 To 180 Step PAS_AZ_DEG               ' pour chaque azimut stocke 0..180
      InterpHRIR ((360# - a) Mod 360#), CDbl(elevAnneau(k)), hL, hR  ' azimut FPGA horaire vers SOFA
      If (a = 0 Or a = 180) And PARTAGE_LR_POLES Then
        s = "  constant  C_LR_COEF_" & a & "_ELV_" & tagAnneau(k) & "  : tab_128_16_typ :=("
        For i = 0 To 127                           ' vecteur unique : moyenne des deux oreilles
          s = s & "X""" & Q15((hL(i) + hR(i)) / 2) & """" & IIf(i < 127, ",", "")  ' coefficient complet
        Next i
        Print #2, s & ");"                         ' ecriture du vecteur
      Else
        s = "  constant  C_LEFT_COEF_" & a & "_ELV_" & tagAnneau(k) & "  : tab_128_16_typ :=("
        For i = 0 To 127                           ' oreille gauche : les 128 coefficients
          s = s & "X""" & Q15(hL(i)) & """" & IIf(i < 127, ",", "")  ' coefficient complet
        Next i
        Print #2, s & ");"                         ' ecriture du vecteur
        s = "  constant  C_RIGHT_COEF_" & a & "_ELV_" & tagAnneau(k) & "  : tab_128_16_typ :=("
        For i = 0 To 127                           ' oreille droite : les 128 coefficients
          s = s & "X""" & Q15(hR(i)) & """" & IIf(i < 127, ",", "")  ' coefficient complet
        Next i
        Print #2, s & ");"                         ' ecriture du vecteur
      End If
    Next a
  Next k
  Print #2, ""                                     ' ligne vide
  Print #2, "end package pkg_coeffs;"              ' fin du package
  Close #2                                         ' fermeture du pkg_coeffs.vhd

  Open cheminS3d For Output As #3                  ' extrait pour pkg_son3d.vhd
  Print #3, "-- Extrait a recopier dans pkg_son3d.vhd (anneaux de 24 entrees)"
  Print #3, "  constant C_NB_ELEVATION   : integer := 3;   -- 3 anneaux d'elevation"
  Print #3, "  constant C_NB_AZIMUTH_M40  : integer := 24; -- entrees par anneau"
  Print #3, "  constant C_NB_AZIMUTH_0   : integer := 24; -- entrees par anneau"
  Print #3, "  constant C_NB_AZIMUTH_P60 : integer := 24; -- entrees par anneau"
  For k = 0 To UBound(tagAnneau)                   ' un anneau constant par elevation
    s = "  constant C_AZIMUTH_ELV_" & tagAnneau(k) & " : t_azimuth :=("
    s = s & " C_LR_COEF_0_ELV_" & tagAnneau(k) & ","     ' index 0 : avant
    For a = 15 To 165 Step PAS_AZ_DEG               ' index 1..11 : moitie gauche
      s = s & " C_LEFT_COEF_" & a & "_ELV_" & tagAnneau(k) & ","
    Next a
    s = s & " C_LR_COEF_180_ELV_" & tagAnneau(k) & ","   ' index 12 : arriere
    For a = 165 To 15 Step -PAS_AZ_DEG              ' index 13..23 : moitie droite
      s = s & " C_RIGHT_COEF_" & a & "_ELV_" & tagAnneau(k) & IIf(a > 15, ",", "")
    Next a
    Print #3, s & ");"                              ' ecriture de l'anneau
  Next k
  Print #3, "  constant C_ELEV_AZIMUTH : t_elevation_typ := ( C_AZIMUTH_ELV_M40, C_AZIMUTH_ELV_0, C_AZIMUTH_ELV_P60 );"
  Close #3                                         ' fermeture de l'extrait

  MsgBox "Generation terminee." & vbCrLf & _
         "Vecteurs ecrits : " & nbVec & " de 128 coefficients (" & nbVec * 128 * 16 & " bits)" & vbCrLf & _
         "Positions couvertes : " & (360 \ PAS_AZ_DEG) * (UBound(tagAnneau) + 1) & _
         " (miroir actif sur l'autre moitie)", vbInformation
End Sub
