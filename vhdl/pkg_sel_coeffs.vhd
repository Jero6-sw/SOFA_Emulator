library ieee;                                        -- bibliotheque ieee
use ieee.std_logic_1164.all;                         -- types logiques standards
use ieee.std_logic_arith.all;                        -- conv_std_logic_vector / ext
use ieee.std_logic_unsigned.all;                     -- arithmetique non signee (style maison)

-- ============================================================================
-- Selection du jeu de coefficients de pkg_coeffs.vhd le plus adapte
-- ENTREES : azimut 0..360 deg (9 bits, 0 = avant, positif horaire)
--           elevation 0..180 deg (8 bits, 0 = pole bas, 90 = horizon, 180 = haut)
-- SORTIE  : anneau d'elevation + index oreille gauche + index oreille droite
-- Reglages de la taille de la table (pre elaboration uniquement) :
--   PAS_AZ_DEG : pas azimutal (doit diviser 180) ; 15 -> 24 entrees/anneau
--   NB_ANNEAUX : 1 a 3 anneaux d'elevation
--   ELEV_ANNEAU_x : elevation codee de chaque anneau (90 = plan horizontal)
-- Arrondis : a mi-chemin, l'azimut penche vers 180 deg, l'elevation vers
-- l'anneau d'index le plus bas.
-- Miroir exploite : R(+theta) = L(-theta), cf. mirroring_coefs.md
-- ============================================================================
package pkg_sel_coeffs_gen is
  generic (
    PAS_AZ_DEG    : integer := 15;                   -- pas azimutal du maillage
    NB_ANNEAUX    : integer := 3;                    -- anneaux d'elevation actifs
    ELEV_ANNEAU_0 : integer := 50;                   -- anneau 0 : -40 deg reels
    ELEV_ANNEAU_1 : integer := 90;                   -- anneau 1 : 0 deg
    ELEV_ANNEAU_2 : integer := 150                    -- anneau 2 : +60 deg
  );

  function f_clog2(v : integer) return integer;      -- precalcul : log2 arrondi haut

  constant C_NB_POS_DEMI  : integer := 180/PAS_AZ_DEG + 1;   -- positions stockees 0..180
  constant C_NB_AZ_ANNEAU : integer := 360/PAS_AZ_DEG;       -- entrees par anneau
  constant C_W_POS        : integer := f_clog2(C_NB_POS_DEMI);   -- largeur index position
  constant C_W_AZ         : integer := f_clog2(C_NB_AZ_ANNEAU); -- largeur index anneau
  constant C_W_EL         : integer := f_clog2(NB_ANNEAUX);     -- largeur index elevation

  type t_elev_anneaux is array (0 to 2) of integer; -- table des elevations codees
  constant C_ELEV_ANNEAUX : t_elev_anneaux :=       -- alimentee par les generics
    (ELEV_ANNEAU_0, ELEV_ANNEAU_1, ELEV_ANNEAU_2);

  type r_sel_typ is record                           -- selection d'un jeu de coefficients
    elev : std_logic_vector(C_W_EL-1 downto 0);     -- index d'anneau
    az_l : std_logic_vector(C_W_AZ-1 downto 0);     -- index anneau, oreille gauche
    az_r : std_logic_vector(C_W_AZ-1 downto 0);     -- index anneau, oreille droite
  end record;

  function f_sel_coeffs(azimut    : std_logic_vector(8 downto 0);  -- 0..360 deg
                        elevation : std_logic_vector(7 downto 0))  -- 0..180 deg
                        return r_sel_typ;

end package pkg_sel_coeffs_gen;

package body pkg_sel_coeffs_gen is

  function f_clog2(v : integer) return integer is    -- precalcul : aucun materiel
    variable r : integer;                            -- largeur courante
  begin
    r := 1;                                         -- minimum 1 bit
    while (2 ** r) < v loop                         -- tant que la plage depasse
      r := r + 1;                                   -- un bit supplementaire
    end loop;
    return r;                                       -- largeur suffisante
  end function f_clog2;

  function f_sel_coeffs(azimut    : std_logic_vector(8 downto 0);
                        elevation : std_logic_vector(7 downto 0)) return r_sel_typ is
    variable sel    : r_sel_typ;                     -- resultat
    variable v_a    : std_logic_vector(8 downto 0);  -- azimut borne 0..360
    variable v_e    : std_logic_vector(7 downto 0);  -- elevation bornee 0..180
    variable v_elev : std_logic_vector(7 downto 0);  -- elevation d'un anneau
    variable v_d    : std_logic_vector(7 downto 0);  -- distance a un anneau
    variable v_dmin : std_logic_vector(7 downto 0);  -- meilleure distance
    variable v_swap : std_logic;                     -- '1' si azimut dans 181..360
    variable v_azm  : std_logic_vector(8 downto 0);  -- azimut replie dans 0..180
    variable v_k    : std_logic_vector(C_W_POS-1 downto 0);  -- position stockee
    variable v_i    : std_logic_vector(C_W_AZ-1 downto 0);   -- index oreille gauche
    variable v_j    : std_logic_vector(C_W_AZ-1 downto 0);  -- index oreille droite
  begin

    -- ---------- anneau d'elevation : le plus proche ----------
    v_e := elevation;                               -- recopie de l'entree
    if v_e > conv_std_logic_vector(180, 8) then     -- bornage defensif
      v_e := conv_std_logic_vector(180, 8);         -- plafonne au pole haut
    end if;
    v_dmin := conv_std_logic_vector(255, 8);        -- distance infinie
    for i in 0 to NB_ANNEAUX-1 loop                 -- chaines deployees a la synthese
      v_elev := conv_std_logic_vector(C_ELEV_ANNEAUX(i), 8);  -- elevation de l'anneau
      if v_e >= v_elev then                         -- comparateur decimal
        v_d := v_e - v_elev;                        -- distance au-dessus
      else                                          -- sinon
        v_d := v_elev - v_e;                        -- distance en dessous
      end if;
      if v_d < v_dmin then                          -- strictement plus proche
        v_dmin := v_d;                              -- distance memorisee
        sel.elev := conv_std_logic_vector(i, C_W_EL);  -- anneau memorise
      end if;                                       -- egalite : index le plus bas
    end loop;

    -- ---------- pliage de l'azimut dans la moitie stockee ----------
    v_a := azimut;                                  -- recopie de l'entree
    if v_a > conv_std_logic_vector(360, 9) then      -- bornage defensif
      v_a := conv_std_logic_vector(360, 9);         -- plafonne au cercle complet
    end if;
    if v_a > conv_std_logic_vector(180, 9) then     -- moitie haute du cercle
      v_swap := '1';                                -- miroir actif
      v_azm := conv_std_logic_vector(360, 9) - v_a; -- 360 - azimut
    else                                            -- moitie basse
      v_swap := '0';                                -- pas de miroir
      v_azm := v_a;                                 -- azimut tel quel
    end if;

    -- ---------- position : multiple de PAS_AZ_DEG le plus proche ----------
    v_k := (others => '0');                         -- position 0 par defaut
    for i in 1 to C_NB_POS_DEMI-1 loop              -- seuils deployes a la synthese
      if v_azm >= conv_std_logic_vector(PAS_AZ_DEG*i - PAS_AZ_DEG/2, 9) then
        v_k := conv_std_logic_vector(i, C_W_POS);   -- dernier seuil franchi
      end if;                                       -- mi-chemin : penche vers 180
    end loop;

    -- ---------- index oreille gauche (image miroir si moitie haute) ----------
    if v_swap = '0' then
      v_i := ext(v_k, C_W_AZ);                      -- extension par zero
    elsif v_k = conv_std_logic_vector(0, C_W_POS) then
      v_i := (others => '0');                       -- proche de 360 : l'avant
    else
      v_i := conv_std_logic_vector(C_NB_AZ_ANNEAU, C_W_AZ) - ext(v_k, C_W_AZ);
    end if;                                         -- soustracteur (image miroir)

    -- ---------- index oreille droite : complementaire ----------
    if v_i = conv_std_logic_vector(0, C_W_AZ) then
      v_j := (others => '0');                       -- l'avant sert aux deux oreilles
    else
      v_j := conv_std_logic_vector(C_NB_AZ_ANNEAU, C_W_AZ) - v_i;  -- symetrie mediane
    end if;

    sel.az_l := v_i;                                -- selection oreille gauche
    sel.az_r := v_j;                                -- selection oreille droite
    return sel;                                     -- selection complete
  end function f_sel_coeffs;

end package body pkg_sel_coeffs_gen;

-- ============================================================================
-- Instanciation par defaut : le reste du code appelle work.pkg_sel_coeffs.
-- La taille de la table se regle uniquement dans ce generic map.
-- ============================================================================
package pkg_sel_coeffs is new work.pkg_sel_coeffs_gen
  generic map (
    PAS_AZ_DEG    => 15,                            -- 24 entrees par anneau
    NB_ANNEAUX    => 3,                             -- 3 anneaux d'elevation
    ELEV_ANNEAU_0 => 50,                            -- -40 deg
    ELEV_ANNEAU_1 => 90,                            -- plan horizontal
    ELEV_ANNEAU_2 => 150                            -- +60 deg
  );
