REPORT zewm_hu_cleanup_empty.

DATA gv_huident TYPE /scwm/huident.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-t01.
  PARAMETERS p_lgnum TYPE /scwm/lgnum OBLIGATORY.
  SELECT-OPTIONS s_huid FOR gv_huident.
  PARAMETERS: p_dhu  TYPE i OBLIGATORY DEFAULT 30,
              p_dlb  TYPE i OBLIGATORY DEFAULT 5,
              p_test AS CHECKBOX DEFAULT abap_true.
SELECTION-SCREEN END OF BLOCK b1.


CLASS lcl_hu_cleanup DEFINITION FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES ty_r_huident TYPE RANGE OF /scwm/huident.

    METHODS constructor
      IMPORTING
        iv_lgnum     TYPE /scwm/lgnum
        it_r_huident TYPE ty_r_huident
        iv_days_hu   TYPE i
        iv_days_lb   TYPE i
        iv_test      TYPE abap_bool.

    METHODS run.

  PRIVATE SECTION.
    CONSTANTS mc_fabkl_default TYPE fabkl VALUE '01'.
    CONSTANTS mc_max_passes    TYPE i VALUE 5.
    CONSTANTS mc_block_size    TYPE i VALUE 1000.
    CONSTANTS mc_max_depth     TYPE i VALUE 50.
    CONSTANTS mc_max_range_sql TYPE i VALUE 500.

    TYPES: BEGIN OF ty_s_cand,
             guid_hu    TYPE /scwm/guid_hu,
             huident    TYPE /scwm/huident,
             created_at TYPE timestamp,
             changed_at TYPE timestamp,
           END OF ty_s_cand,
           ty_t_cand TYPE HASHED TABLE OF ty_s_cand WITH UNIQUE KEY guid_hu.

    TYPES: BEGIN OF ty_s_hu_state,
             guid_hu     TYPE /scwm/guid_hu,
             has_stock   TYPE abap_bool,
             top         TYPE abap_bool,
             bottom      TYPE abap_bool,
             parent_guid TYPE /scwm/guid_hu,
             root_guid   TYPE /scwm/guid_hu,
           END OF ty_s_hu_state,
           ty_t_hu_state TYPE HASHED TABLE OF ty_s_hu_state
             WITH UNIQUE KEY guid_hu
             WITH NON-UNIQUE SORTED KEY by_parent COMPONENTS parent_guid.

    TYPES: BEGIN OF ty_s_link,
             guid        TYPE /scwm/guid_hu,
             guid_parent TYPE /scwm/guid_hu,
           END OF ty_s_link,
           ty_t_link TYPE HASHED TABLE OF ty_s_link WITH UNIQUE KEY guid.

    TYPES: BEGIN OF ty_s_root,
             root_guid TYPE /scwm/guid_hu,
             all_empty TYPE abap_bool,
             members   TYPE i,
           END OF ty_s_root,
           ty_t_root TYPE HASHED TABLE OF ty_s_root WITH UNIQUE KEY root_guid.

    TYPES: BEGIN OF ty_s_wt,
             guid_hu    TYPE /scwm/guid_hu,
             tanum      TYPE /scwm/tanum,
             created_at TYPE timestamp,
           END OF ty_s_wt,
           ty_t_wt TYPE SORTED TABLE OF ty_s_wt
             WITH NON-UNIQUE KEY guid_hu
             WITH NON-UNIQUE SORTED KEY by_tanum COMPONENTS tanum.

    TYPES ty_t_guid  TYPE HASHED TABLE OF /scwm/guid_hu WITH UNIQUE KEY table_line.
    TYPES ty_t_tanum TYPE SORTED TABLE OF /scwm/tanum WITH UNIQUE KEY table_line.

    TYPES: BEGIN OF ty_s_cutoff,
             hu    TYPE dats,
             lb    TYPE dats,
             hu_ts TYPE timestamp,
           END OF ty_s_cutoff.

    TYPES: BEGIN OF ty_s_stats,
             db_selected  TYPE i,
             passes       TYPE i,
             no_state     TYPE i,
             skipped_hier TYPE i,
             skipped_lb   TYPE i,
             wt_cancelled TYPE i,
             hu_deleted   TYPE i,
             errors       TYPE i,
           END OF ty_s_stats.

    TYPES: BEGIN OF ty_s_result,
             ok   TYPE abap_bool,
             text TYPE string,
           END OF ty_s_result.

    DATA mv_lgnum       TYPE /scwm/lgnum.
    DATA mt_r_huident   TYPE ty_r_huident.
    DATA mv_days_hu     TYPE i.
    DATA mv_days_lb     TYPE i.
    DATA mv_test        TYPE abap_bool.
    DATA ms_cutoff      TYPE ty_s_cutoff.
    DATA ms_stats       TYPE ty_s_stats.
    DATA mt_pool        TYPE ty_t_cand.
    DATA mt_states      TYPE ty_t_hu_state.
    DATA mt_root        TYPE ty_t_root.
    DATA mt_wt          TYPE ty_t_wt.
    DATA mt_sim_deleted TYPE ty_t_guid.

    METHODS determine_cutoff_dates
      RETURNING VALUE(rs_cutoff) TYPE ty_s_cutoff.

    METHODS get_fabkl
      RETURNING VALUE(rv_fabkl) TYPE fabkl.

    METHODS subtract_workdays
      IMPORTING
        iv_date        TYPE dats
        iv_days        TYPE i
        iv_fabkl       TYPE fabkl
      RETURNING
        VALUE(rv_date) TYPE dats.

    METHODS select_candidate_pool
      RETURNING VALUE(rt_pool) TYPE ty_t_cand.

    METHODS read_hu_states
      IMPORTING
        it_guid          TYPE ty_t_guid
      RETURNING
        VALUE(rt_states) TYPE ty_t_hu_state.

    METHODS read_hu_block
      IMPORTING
        it_block         TYPE /scwm/tt_guid_hu
      RETURNING
        VALUE(rt_states) TYPE ty_t_hu_state.

    METHODS find_root
      IMPORTING
        iv_guid_hu     TYPE /scwm/guid_hu
        it_link        TYPE ty_t_link
      RETURNING
        VALUE(rv_root) TYPE /scwm/guid_hu.

    METHODS build_root_map
      RETURNING VALUE(rt_hier) TYPE ty_t_hu_state.

    METHODS merge_states
      IMPORTING it_new TYPE ty_t_hu_state.

    METHODS refresh_states
      IMPORTING it_guid TYPE ty_t_guid.

    METHODS read_open_wts
      RETURNING VALUE(rt_wt) TYPE ty_t_wt.

    METHODS process_passes.

    METHODS process_pass
      IMPORTING
        it_todo           TYPE ty_t_guid
      RETURNING
        VALUE(rt_parents) TYPE ty_t_guid.

    METHODS simulate_parent_states
      IMPORTING it_parents TYPE ty_t_guid.

    METHODS process_hu
      IMPORTING
        is_cand           TYPE ty_s_cand
        is_state          TYPE ty_s_hu_state
      RETURNING
        VALUE(rv_deleted) TYPE abap_bool.

    METHODS has_younger_wt
      IMPORTING
        iv_guid_hu       TYPE /scwm/guid_hu
      RETURNING
        VALUE(rv_result) TYPE abap_bool.

    METHODS get_open_tanums
      IMPORTING
        iv_guid_hu      TYPE /scwm/guid_hu
      RETURNING
        VALUE(rt_tanum) TYPE ty_t_tanum.

    METHODS cancel_wts
      IMPORTING
        it_tanum         TYPE ty_t_tanum
      RETURNING
        VALUE(rs_result) TYPE ty_s_result.

    METHODS remove_cancelled_wts
      IMPORTING it_tanum TYPE ty_t_tanum.

    METHODS delete_hu
      IMPORTING
        iv_guid_hu       TYPE /scwm/guid_hu
      RETURNING
        VALUE(rs_result) TYPE ty_s_result.

    METHODS get_sy_message_text
      RETURNING VALUE(rv_text) TYPE string.

    METHODS get_ref_date
      IMPORTING
        is_cand        TYPE ty_s_cand
      RETURNING
        VALUE(rv_date) TYPE dats.

    METHODS timestamp_to_date
      IMPORTING
        iv_ts          TYPE timestamp
      RETURNING
        VALUE(rv_date) TYPE dats.

    METHODS log_info
      IMPORTING iv_text TYPE string.

    METHODS log_error
      IMPORTING iv_text TYPE string.

    METHODS log_summary.

ENDCLASS.


CLASS lcl_hu_cleanup IMPLEMENTATION.

  METHOD constructor.
    mv_lgnum     = iv_lgnum.
    mt_r_huident = it_r_huident.
    mv_days_hu   = iv_days_hu.
    mv_days_lb   = iv_days_lb.
    mv_test      = iv_test.
  ENDMETHOD.


  METHOD run.
    " Hauptablauf:
    " 1. Stichtage ermitteln
    " 2. Pool lesen (Alters- und HU-Filter direkt in der SQL)
    " 3. Zustände der Pool-HUs lesen
    " 4. Hierarchien der verschachtelten Pool-HUs komplett lesen und bewerten
    " 5. Offene LBs (Quelle UND Ziel) der Pool-HUs lesen
    " 6. Pässe: Pass 1 über den ganzen Pool, ab Pass 2 nur die Eltern gelöschter HUs
    log_info( |Start HU-Bereinigung LGNUM { mv_lgnum }, Werktage HU { mv_days_hu }, | &&
              |Werktage LB { mv_days_lb }, Testmodus { mv_test }, | &&
              |HU-Selektion { lines( mt_r_huident ) } Zeile(n)| ).

    " Negative Werktage würden den Stichtag in die Zukunft legen → junge HUs würden
    " gelöscht. Deshalb hier abbrechen, bevor irgendetwas selektiert wird.
    IF mv_days_hu < 0 OR mv_days_lb < 0.
      log_error( |Werktage dürfen nicht negativ sein (HU { mv_days_hu }, LB { mv_days_lb }). Abbruch.| ).
      RETURN.
    ENDIF.

    ms_cutoff = determine_cutoff_dates( ).
    log_info( |Stichtag HU-Änderung <= { ms_cutoff-hu DATE = USER }, | &&
              |Stichtag LB-Anlage <= { ms_cutoff-lb DATE = USER }| ).

    mt_pool = select_candidate_pool( ).

    IF mt_pool IS INITIAL.
      log_info( |Keine HUs mit passendem Datum / passender Selektion gefunden.| ).
      log_summary( ).
      RETURN.
    ENDIF.

    " Zustände der Pool-HUs; HU_SELECT_GEN kann zusätzliche Hierarchie-HUs liefern
    mt_states = read_hu_states( VALUE #( FOR ls_pool IN mt_pool ( ls_pool-guid_hu ) ) ).

    " Hierarchie-Lesung von der Wurzel aus ist vollständiger → überschreibt die Pool-Zustände
    merge_states( build_root_map( ) ).

    mt_wt = read_open_wts( ).

    DATA(lv_roots_empty) = REDUCE i( INIT n = 0
                                     FOR ls_root IN mt_root WHERE ( all_empty = abap_true )
                                     NEXT n += 1 ).
    log_info( |{ lines( mt_states ) } HU-Zustände gelesen, { lines( mt_root ) } Hierarchien betroffen, | &&
              |davon { lv_roots_empty } komplett leer; { lines( mt_wt ) } offene LB-Zuordnung(en) (Quelle/Ziel).| ).

    process_passes( ).

    log_summary( ).
  ENDMETHOD.


  METHOD determine_cutoff_dates.
    " Beide Stichtage = heute minus N Werktage (Fabrikkalender der Lagernummer).
    " Der HU-Stichtag wird zusätzlich als Zeitstempel (Tagesende) für die SQL gebraucht.
    DATA(lv_fabkl) = get_fabkl( ).

    rs_cutoff = VALUE #(
      hu = subtract_workdays( iv_date = sy-datum iv_days = mv_days_hu iv_fabkl = lv_fabkl )
      lb = subtract_workdays( iv_date = sy-datum iv_days = mv_days_lb iv_fabkl = lv_fabkl ) ).

    CONVERT DATE rs_cutoff-hu TIME '235959'
      INTO TIME STAMP rs_cutoff-hu_ts TIME ZONE sy-zonlo.
  ENDMETHOD.


  METHOD get_fabkl.
    DATA lv_werks TYPE t001w-werks.

    " 1. ERP-Werk zur EWM-Lagernummer über Zuordnungstabelle ermitteln
    SELECT SINGLE plant
      FROM /scwm/tmapstloc
      WHERE lgnum = @mv_lgnum
      INTO @lv_werks.

    IF sy-subrc = 0 AND lv_werks IS NOT INITIAL.
      " 2. Fabrikkalender über das ermittelte Werk auslesen
      SELECT SINGLE fabkl
        FROM t001w
        WHERE werks = @lv_werks
        INTO @rv_fabkl.
    ENDIF.

    " 3. Fallback auf Default, falls kein Kalender ermittelt werden konnte
    IF rv_fabkl IS INITIAL.
      rv_fabkl = mc_fabkl_default.
      log_info( |Kein Fabrikkalender für Lagernummer { mv_lgnum } ermittelt, verwende Default { rv_fabkl }.| ).
    ENDIF.
  ENDMETHOD.


  METHOD subtract_workdays.
    " Werktage abziehen über Standard-FB; bei Fehler Fallback auf Kalendertage
    " (wird geloggt, damit der Fallback nicht unbemerkt bleibt)
    DATA lv_return TYPE sy-subrc.

    CALL FUNCTION 'BKK_ADD_WORKINGDAY'
      EXPORTING
        i_date      = iv_date
        i_days      = iv_days * -1
        i_calendar1 = iv_fabkl
      IMPORTING
        e_date      = rv_date
        e_return    = lv_return.

    IF lv_return <> 0 OR rv_date IS INITIAL.
      rv_date = iv_date - iv_days.
      log_error( |Werktagsberechnung fehlgeschlagen (Kalender { iv_fabkl }, Return { lv_return }). | &&
                 |Fallback Kalendertage: { rv_date DATE = USER }.| ).
    ENDIF.
  ENDMETHOD.


  METHOD select_candidate_pool.
    " Pool = alle physisch realen HUs der Lagernummer
    "   - eingeschränkt auf die HU-Selektion (leere Selektion = alle)
    "   - Referenzdatum (CHANGED_AT, Fallback CREATED_AT) auf/vor dem HU-Stichtag
    " Der Altersfilter gilt immer, auch bei gefüllter HU-Selektion.
    " KEIN Leer-Filter hier – der wird je Pass aus den Zuständen geprüft, weil sich der
    " Inhalt durch das Löschen von Sub-HUs im Lauf ändert. Das Referenzdatum ist damit
    " eingefroren: das Auspacken der Kinder ändert CHANGED_AT der Eltern, wirft sie aber
    " nicht mehr aus dem Pool.
    " Direkt in die Hashed-Tabelle selektieren – keine Umkopie, keine Konvertierung je Zeile.
    " Große HU-Selektion (z. B. tausende Einzelwerte aus Excel) NICHT an die DB geben:
    " die Range wird 1:1 in die SQL-Anweisung expandiert und kann deren Größenlimit
    " sprengen (Dump). Dann ohne HU-Filter selektieren und in ABAP filtern –
    " IN auf eine Range hat in ABAP kein Größenlimit und behält die volle
    " Range-Semantik (BT, CP, E-Zeilen).
    DATA lt_r_huident_sql TYPE ty_r_huident.

    IF lines( mt_r_huident ) <= mc_max_range_sql.
      lt_r_huident_sql = mt_r_huident.
    ENDIF.

    TRY.
        SELECT guid_hu, huident, created_at, changed_at
          FROM /scwm/huhdr
          WHERE lgnum   =  @mv_lgnum
            AND vhi     =  @wmegc_vhi_real
            AND huident IN @lt_r_huident_sql
            AND ( ( changed_at <> 0 AND changed_at <= @ms_cutoff-hu_ts )
               OR ( changed_at  = 0 AND created_at <= @ms_cutoff-hu_ts ) )
          INTO CORRESPONDING FIELDS OF TABLE @rt_pool.

      CATCH cx_sy_open_sql_db INTO DATA(lx_sql).
        ms_stats-errors += 1.
        log_error( |Pool-Selektion fehlgeschlagen: { lx_sql->get_text( ) }| ).
        rt_pool = VALUE #( ).
        RETURN.
    ENDTRY.

    IF lt_r_huident_sql IS INITIAL AND mt_r_huident IS NOT INITIAL.
      DELETE rt_pool WHERE huident NOT IN mt_r_huident.
    ENDIF.

    ms_stats-db_selected = lines( rt_pool ).
    log_info( |Pool: { ms_stats-db_selected } HU(s) alt genug.| ).
  ENDMETHOD.


  METHOD read_hu_states.
    " HU-Zustände in Blöcken à MC_BLOCK_SIZE lesen.
    " Blockende über eigenen Zähler bestimmen:
    "   - SY-TABIX ist im LOOP über eine Hashed-Tabelle immer 0
    "   - APPEND überschreibt SY-TABIX zusätzlich mit der Zeilennummer in LT_BLOCK
    " (genau das hat in der Vorversion dazu geführt, dass der letzte, nicht volle Block
    "  bei mehr als MC_BLOCK_SIZE HUs nie gelesen wurde)
    DATA lt_block TYPE /scwm/tt_guid_hu.
    DATA lv_count TYPE i.

    DATA(lv_total) = lines( it_guid ).

    LOOP AT it_guid ASSIGNING FIELD-SYMBOL(<lv_guid>).
      lv_count += 1.
      APPEND VALUE #( guid_hu = <lv_guid> ) TO lt_block.

      " Block noch nicht voll und nicht letzte Zeile → weiter sammeln
      IF lines( lt_block ) < mc_block_size AND lv_count < lv_total.
        CONTINUE.
      ENDIF.

      DATA(lt_block_states) = read_hu_block( lt_block ).

      " Einzel-INSERT: Duplikate (HU in mehreren Blöcken geliefert) werden mit
      " SY-SUBRC = 4 ignoriert – INSERT LINES OF würde bei Duplikaten abbrechen
      LOOP AT lt_block_states ASSIGNING FIELD-SYMBOL(<ls_state>).
        INSERT <ls_state> INTO TABLE rt_states.
      ENDLOOP.

      lt_block = VALUE #( ).
    ENDLOOP.
  ENDMETHOD.


  METHOD read_hu_block.
    " Ein Block über /SCWM/HU_SELECT_GEN.
    " "Leer" = keine HUITM-Zeile außer Packhilfsmitteln (VSI = PHM).
    " Hierarchie aus ET_HUTREE: einmal in eine Hashed-Tabelle Kind → Elternteil
    " übernehmen, damit Elternteil und Wurzel per Schlüsselzugriff statt per
    " linearer Suche im Tree bestimmt werden.
    DATA lt_huhdr      TYPE /scwm/tt_huhdr_int.
    DATA lt_huitm      TYPE /scwm/tt_huitm_int.
    DATA lt_hutree     TYPE /scwm/tt_hutree.
    DATA lt_link       TYPE ty_t_link.
    DATA lt_with_stock TYPE ty_t_guid.
    DATA lv_subrc      TYPE sy-subrc.

    CALL FUNCTION '/SCWM/HU_SELECT_GEN'
      EXPORTING
        iv_lgnum   = mv_lgnum
        it_guid_hu = it_block
      IMPORTING
        et_huhdr   = lt_huhdr
        et_huitm   = lt_huitm
        et_hutree  = lt_hutree
      EXCEPTIONS
        not_found  = 1
        error      = 2
        OTHERS     = 3.

    lv_subrc = sy-subrc.

    " NOT_FOUND (1) ist kein Fehler: HUs existieren nicht mehr → kein Zustand.
    " Die betroffenen HUs werden später als "ohne Zustand" gezählt und geloggt.
    IF lv_subrc > 1.
      ms_stats-errors += 1.
      log_error( |/SCWM/HU_SELECT_GEN fehlgeschlagen (SY-SUBRC { lv_subrc }), | &&
                 |Block mit { lines( it_block ) } HU(s) übersprungen.| ).
      RETURN.
    ENDIF.

    " Kind → Elternteil als Hashed-Tabelle (Duplikate im Tree werden ignoriert)
    LOOP AT lt_hutree ASSIGNING FIELD-SYMBOL(<ls_tree>).
      INSERT VALUE #( guid        = <ls_tree>-guid
                      guid_parent = <ls_tree>-guid_parent ) INTO TABLE lt_link.
    ENDLOOP.

    " HUs mit echtem Bestand (Items, die keine Packhilfsmittel sind) einmalig ermitteln
    LOOP AT lt_huitm ASSIGNING FIELD-SYMBOL(<ls_itm>) WHERE vsi <> wmegc_vsi_phm.
      INSERT <ls_itm>-guid_parent INTO TABLE lt_with_stock.
    ENDLOOP.

    LOOP AT lt_huhdr ASSIGNING FIELD-SYMBOL(<ls_huhdr>).
      INSERT VALUE #( guid_hu     = <ls_huhdr>-guid_hu
                      has_stock   = xsdbool( line_exists( lt_with_stock[ table_line = <ls_huhdr>-guid_hu ] ) )
                      top         = <ls_huhdr>-top
                      bottom      = <ls_huhdr>-bottom
                      parent_guid = VALUE #( lt_link[ guid = <ls_huhdr>-guid_hu ]-guid_parent OPTIONAL )
                      root_guid   = find_root( iv_guid_hu = <ls_huhdr>-guid_hu
                                               it_link    = lt_link ) )
        INTO TABLE rt_states.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_root.
    " Wurzel über die Kette Kind → Elternteil (Schlüsselzugriff je Ebene).
    " Ist die HU nicht verlinkt oder hat keinen Elternteil, ist sie selbst die Wurzel.
    " Bei Zyklus oder zu tiefer Hierarchie: Wurzel leer zurückgeben → die HU wird
    " in BUILD_ROOT_MAP / PROCESS_HU konservativ gesperrt.
    rv_root = iv_guid_hu.

    DO mc_max_depth TIMES.
      DATA(lv_parent) = VALUE /scwm/guid_hu( it_link[ guid = rv_root ]-guid_parent OPTIONAL ).
      IF lv_parent IS INITIAL.
        RETURN.
      ENDIF.
      rv_root = lv_parent.
    ENDDO.

    ms_stats-errors += 1.
    log_error( |Hierarchie-Zyklus oder Tiefe > { mc_max_depth } bei HU-GUID { iv_guid_hu }, HU gesperrt.| ).
    rv_root = VALUE #( ).
  ENDMETHOD.


  METHOD build_root_map.
    " Nur verschachtelte Pool-HUs (nicht TOP und BOTTOM zugleich) brauchen eine Hierarchieprüfung.
    " 1) Wurzeln dieser HUs einsammeln
    " 2) Hierarchien über die Wurzel-GUIDs komplett lesen (Rückgabe → wird in MT_STATES gemischt)
    " 3) In EINEM Durchlauf je Wurzel Mitglieder zählen und Bestand prüfen:
    "    komplett leer, wenn KEIN Mitglied echten Bestand hat
    DATA lt_roots TYPE ty_t_guid.

    LOOP AT mt_pool ASSIGNING FIELD-SYMBOL(<ls_pool>).
      ASSIGN mt_states[ guid_hu = <ls_pool>-guid_hu ] TO FIELD-SYMBOL(<ls_state>).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      IF <ls_state>-top = abap_true AND <ls_state>-bottom = abap_true.
        " Alleinstehend – keine Hierarchie
        CONTINUE.
      ENDIF.
      IF <ls_state>-root_guid IS INITIAL.
        " Zyklus / Tiefe – bereits in FIND_ROOT geloggt, bleibt gesperrt
        CONTINUE.
      ENDIF.
      INSERT <ls_state>-root_guid INTO TABLE lt_roots.
    ENDLOOP.

    IF lt_roots IS INITIAL.
      RETURN.
    ENDIF.

    mt_root = VALUE #( FOR lv_root IN lt_roots ( root_guid = lv_root all_empty = abap_true ) ).

    " Hierarchien lesen – ET_HUHDR/ET_HUITM/ET_HUTREE enthalten Top + alle Sub-HUs
    rt_hier = read_hu_states( lt_roots ).

    " Ein Durchlauf statt REDUCE je Wurzel: Mitglieder zählen + Bestand prüfen
    LOOP AT rt_hier ASSIGNING FIELD-SYMBOL(<ls_member>).
      ASSIGN mt_root[ root_guid = <ls_member>-root_guid ] TO FIELD-SYMBOL(<ls_root>).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      <ls_root>-members += 1.
      IF <ls_member>-has_stock = abap_true.
        <ls_root>-all_empty = abap_false.
      ENDIF.
    ENDLOOP.

    " Schutz 1: kommt eine Wurzel ohne Mitglieder zurück (nur der Top selbst), hat
    " HU_SELECT_GEN die Hierarchie nicht mitgeliefert → konservativ sperren
    LOOP AT mt_root ASSIGNING <ls_root> WHERE members <= 1.
      <ls_root>-all_empty = abap_false.
      ms_stats-errors += 1.
      log_error( |Hierarchie { <ls_root>-root_guid }: nur { <ls_root>-members } Mitglied gelesen, gesperrt.| ).
    ENDLOOP.

    " Schutz 2: die ermittelte Wurzel muss eine echte Top-HU sein. Liefert ET_HUTREE
    " die Kette nach oben nicht vollständig, endet FIND_ROOT bei einer Zwischen-HU –
    " dann würde nur ein Teilbaum geprüft und Bestand in der echten Top-HU oder in
    " Geschwister-HUs übersehen → Hierarchie konservativ sperren
    LOOP AT mt_root ASSIGNING <ls_root> WHERE all_empty = abap_true.
      DATA(ls_top) = VALUE ty_s_hu_state( rt_hier[ guid_hu = <ls_root>-root_guid ] OPTIONAL ).
      IF ls_top-top = abap_true AND ls_top-root_guid = <ls_root>-root_guid.
        CONTINUE.
      ENDIF.
      <ls_root>-all_empty = abap_false.
      ms_stats-errors += 1.
      log_error( |Hierarchie { <ls_root>-root_guid }: Wurzel ist keine Top-HU, gesperrt.| ).
    ENDLOOP.

    log_info( |{ lines( lt_roots ) } Hierarchien gelesen ({ lines( rt_hier ) } HUs).| ).
  ENDMETHOD.


  METHOD merge_states.
    " Neue Zustände übernehmen: vorhandene überschreiben, fehlende ergänzen
    LOOP AT it_new ASSIGNING FIELD-SYMBOL(<ls_new>).
      MODIFY TABLE mt_states FROM <ls_new>.
      IF sy-subrc <> 0.
        INSERT <ls_new> INTO TABLE mt_states.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD refresh_states.
    " Echtlauf ab Pass 2: Zustände der Eltern live neu lesen.
    " ROOT_GUID bleibt erhalten – die Hierarchie war bereits komplett leer (sonst wäre
    " das Kind nicht gelöscht worden), und eine Einzel-Lesung des Elternteils liefert
    " ggf. nicht die Kette nach oben.
    " Aus demselben Grund PARENT_GUID behalten, wenn die Neulesung keinen Elternteil
    " liefert – sonst würde bei 3+ Ebenen der Großelternteil nie in den nächsten Pass
    " kommen (Echtlauf würde vom Testlauf abweichen).
    " Eltern, die nicht mehr gelesen werden (zwischenzeitlich gelöscht), verlieren
    " ihren Zustand und werden in PROCESS_PASS als "ohne Zustand" geloggt.
    DATA(lt_new) = read_hu_states( it_guid ).

    LOOP AT it_guid ASSIGNING FIELD-SYMBOL(<lv_guid>).
      IF NOT line_exists( lt_new[ guid_hu = <lv_guid> ] ).
        DELETE TABLE mt_states WITH TABLE KEY guid_hu = <lv_guid>.
      ENDIF.
    ENDLOOP.

    LOOP AT lt_new ASSIGNING FIELD-SYMBOL(<ls_new>).
      ASSIGN mt_states[ guid_hu = <ls_new>-guid_hu ] TO FIELD-SYMBOL(<ls_old>).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      DATA(ls_upd) = VALUE ty_s_hu_state(
        BASE <ls_new>
        root_guid   = <ls_old>-root_guid
        parent_guid = COND #( WHEN <ls_new>-parent_guid IS INITIAL
                              THEN <ls_old>-parent_guid
                              ELSE <ls_new>-parent_guid ) ).
      MODIFY TABLE mt_states FROM ls_upd.
    ENDLOOP.
  ENDMETHOD.


  METHOD read_open_wts.
    " Alle offenen LBs lesen, bei denen eine Pool-HU Quelle ODER Ziel ist.
    " Zwei getrennte Zugriffe statt OR – so kann die DB je Feld einen Index nutzen.
    " Beide landen mit der HU als Schlüssel in derselben Tabelle und werden
    " identisch behandelt (Alters-Regel, Storno).
    IF mt_pool IS INITIAL.
      RETURN.
    ENDIF.

    " Quell-HU
    SELECT sguid_hu AS guid_hu, tanum, created_at
      FROM /scwm/ordim_o
      FOR ALL ENTRIES IN @mt_pool
      WHERE lgnum    = @mv_lgnum
        AND sguid_hu = @mt_pool-guid_hu
      INTO CORRESPONDING FIELDS OF TABLE @rt_wt.

    " Ziel-HU
    SELECT dguid_hu AS guid_hu, tanum, created_at
      FROM /scwm/ordim_o
      FOR ALL ENTRIES IN @mt_pool
      WHERE lgnum    = @mv_lgnum
        AND dguid_hu = @mt_pool-guid_hu
      APPENDING CORRESPONDING FIELDS OF TABLE @rt_wt.
  ENDMETHOD.


  METHOD process_passes.
    " Pass 1 über den ganzen Pool, ab Pass 2 nur die Eltern der gelöschten HUs.
    " Testmodus: nichts wurde gelöscht → BOTTOM der Eltern simulieren.
    " Echtlauf: Zustände der Eltern live neu lesen.
    DATA lt_todo TYPE ty_t_guid.

    lt_todo = VALUE #( FOR ls_pool IN mt_pool ( ls_pool-guid_hu ) ).

    DO mc_max_passes TIMES.
      ms_stats-passes = sy-index.
      log_info( |--- Pass { ms_stats-passes }: { lines( lt_todo ) } HU(s) zu prüfen ---| ).

      DATA(lt_parents) = process_pass( lt_todo ).

      IF lt_parents IS INITIAL.
        RETURN.
      ENDIF.

      IF mv_test = abap_true.
        simulate_parent_states( lt_parents ).
      ELSE.
        refresh_states( lt_parents ).
      ENDIF.

      lt_todo = lt_parents.
    ENDDO.

    " Keine stille Kappung: offene Eltern nach dem letzten Pass melden
    log_info( |Maximale Passzahl { mc_max_passes } erreicht, | &&
              |{ lines( lt_todo ) } Elternteil(e) nicht mehr geprüft.| ).
  ENDMETHOD.


  METHOD process_pass.
    " Ein Pass über die übergebenen HUs. Rückgabe: Eltern gelöschter HUs, die selbst
    " im Pool liegen – nur die sind im nächsten Pass relevant.
    LOOP AT it_todo ASSIGNING FIELD-SYMBOL(<lv_guid>).
      ASSIGN mt_pool[ guid_hu = <lv_guid> ] TO FIELD-SYMBOL(<ls_cand>).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.

      ASSIGN mt_states[ guid_hu = <lv_guid> ] TO FIELD-SYMBOL(<ls_state>).
      IF sy-subrc <> 0.
        " Kein Zustand gelesen → HU existiert nicht mehr oder Lesefehler (dann bereits geloggt)
        ms_stats-no_state += 1.
        log_info( |HU { <ls_cand>-huident }: kein Zustand gelesen, aus Pool entfernt.| ).
        DELETE TABLE mt_pool WITH TABLE KEY guid_hu = <lv_guid>.
        CONTINUE.
      ENDIF.

      IF process_hu( is_cand = <ls_cand> is_state = <ls_state> ) = abap_false.
        CONTINUE.
      ENDIF.

      " Elternteil vormerken, wenn es selbst im Pool liegt
      IF <ls_state>-parent_guid IS NOT INITIAL
         AND line_exists( mt_pool[ guid_hu = <ls_state>-parent_guid ] ).
        INSERT <ls_state>-parent_guid INTO TABLE rt_parents.
      ENDIF.

      DELETE TABLE mt_pool WITH TABLE KEY guid_hu = <lv_guid>.
    ENDLOOP.
  ENDMETHOD.


  METHOD simulate_parent_states.
    " Testmodus: ein Elternteil gilt als BOTTOM, wenn ALLE seine Kinder (laut gelesener
    " Hierarchie in MT_STATES) in diesem Lauf virtuell gelöscht wurden.
    " Kinder über den Sekundärschlüssel BY_PARENT statt über alle Zustände suchen.
    " HAS_STOCK bleibt, wie gelesen – das Löschen leerer Kinder ändert den Bestand
    " des Elternteils nicht.
    DATA lv_all_deleted TYPE abap_bool.

    LOOP AT it_parents ASSIGNING FIELD-SYMBOL(<lv_parent>).
      ASSIGN mt_states[ guid_hu = <lv_parent> ] TO FIELD-SYMBOL(<ls_parent>).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.

      lv_all_deleted = abap_true.
      LOOP AT mt_states ASSIGNING FIELD-SYMBOL(<ls_child>)
           USING KEY by_parent WHERE parent_guid = <lv_parent>.
        IF NOT line_exists( mt_sim_deleted[ table_line = <ls_child>-guid_hu ] ).
          lv_all_deleted = abap_false.
          EXIT.
        ENDIF.
      ENDLOOP.

      IF lv_all_deleted = abap_true.
        <ls_parent>-bottom = abap_true.
        log_info( |TEST – Elternteil { <lv_parent> }: alle Kinder virtuell gelöscht, gilt als BOTTOM.| ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD process_hu.
    " Verarbeitung einer einzelnen HU mit Fehlerisolation:
    " (verschachtelt: Hierarchie komplett leer?) → leer + unterste Ebene? →
    " jüngere LB? skip → LBs stornieren → löschen.
    " Rückgabe true nur, wenn die HU aus dem Pool raus darf.
    IF is_state-top = abap_false OR is_state-bottom = abap_false.
      " Verschachtelt: irgendwo in der Hierarchie Bestand → HU bleibt, auch wenn sie selbst leer ist
      ASSIGN mt_root[ root_guid = is_state-root_guid ] TO FIELD-SYMBOL(<ls_root>).
      IF sy-subrc <> 0.
        ms_stats-skipped_hier += 1.
        RETURN.
      ENDIF.
      IF <ls_root>-all_empty = abap_false.
        ms_stats-skipped_hier += 1.
        RETURN.
      ENDIF.
    ENDIF.

    IF is_state-has_stock = abap_true OR is_state-bottom = abap_false.
      " Echter Bestand bzw. noch Sub-HUs → in diesem Pass nicht dran (Kinder zuerst)
      RETURN.
    ENDIF.

    IF has_younger_wt( is_cand-guid_hu ) = abap_true.
      ms_stats-skipped_lb += 1.
      log_info( |HU { is_cand-huident }: offene LB (Quelle/Ziel) jünger als Stichtag vorhanden, übersprungen.| ).
      RETURN.
    ENDIF.

    " Alle offenen LBs der HU (Quelle und Ziel), je LB-Nummer nur einmal
    DATA(lt_tanum) = get_open_tanums( is_cand-guid_hu ).

    IF mv_test = abap_true.
      log_info( |HU { is_cand-huident } (Ref-Datum { get_ref_date( is_cand ) DATE = USER }): | &&
                |TEST – { lines( lt_tanum ) } LB(s) würden storniert, HU würde gelöscht.| ).
      " Virtuell gelöscht merken, damit der nächste Pass das Elternteil als BOTTOM simulieren kann
      INSERT is_cand-guid_hu INTO TABLE mt_sim_deleted.
      " Zähler und LB-Puffer wie im Echtlauf führen: eine LB, die zwei Pool-HUs
      " betrifft (Quelle + Ziel), wird so auch im Test nur einmal gezählt
      ms_stats-wt_cancelled += lines( lt_tanum ).
      ms_stats-hu_deleted   += 1.
      remove_cancelled_wts( lt_tanum ).
      rv_deleted = abap_true.
      RETURN.
    ENDIF.

    IF lt_tanum IS NOT INITIAL.
      DATA(ls_cancel) = cancel_wts( lt_tanum ).
      IF ls_cancel-ok = abap_false.
        ms_stats-errors += 1.
        log_error( |HU { is_cand-huident }: LB-Storno fehlgeschlagen – { ls_cancel-text }. HU übersprungen.| ).
        RETURN.
      ENDIF.
      ms_stats-wt_cancelled += lines( lt_tanum ).
      " Stornierte LBs aus dem Puffer nehmen – über die LB-Nummer, damit auch die
      " Zuordnung zur jeweils anderen HU (Quelle ↔ Ziel) verschwindet
      remove_cancelled_wts( lt_tanum ).
      log_info( |HU { is_cand-huident }: { lines( lt_tanum ) } LB(s) storniert.| ).
    ENDIF.

    DATA(ls_delete) = delete_hu( is_cand-guid_hu ).
    " Puffer des Transaction Managers nach echten Änderungen zurücksetzen –
    " sonst liest REFRESH_STATES im nächsten Pass veraltete Daten
    /scwm/cl_tm=>cleanup( ).

    IF ls_delete-ok = abap_false.
      ms_stats-errors += 1.
      log_error( |HU { is_cand-huident }: Löschen fehlgeschlagen – { ls_delete-text }.| ).
      RETURN.
    ENDIF.

    ms_stats-hu_deleted += 1.
    rv_deleted = abap_true.
    log_info( |HU { is_cand-huident } (Ref-Datum { get_ref_date( is_cand ) DATE = USER }) gelöscht.| ).
  ENDMETHOD.


  METHOD has_younger_wt.
    " Liegt eine offene LB (HU als Quelle oder Ziel) mit Anlagedatum nach dem
    " LB-Stichtag vor, wird die HU komplett übersprungen (kein Storno, keine Löschung).
    " LOOP mit Primärschlüssel auf sortierter Tabelle → Binärsuche.
    LOOP AT mt_wt ASSIGNING FIELD-SYMBOL(<ls_wt>) WHERE guid_hu = iv_guid_hu.
      DATA(lv_created) = timestamp_to_date( <ls_wt>-created_at ).
      IF lv_created IS INITIAL OR lv_created > ms_cutoff-lb.
        rv_result = abap_true.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD get_open_tanums.
    " Eindeutige LB-Nummern der HU – eine LB kann die HU als Quelle UND Ziel haben.
    " Einzel-INSERT in die Unique-Tabelle ignoriert Duplikate.
    LOOP AT mt_wt ASSIGNING FIELD-SYMBOL(<ls_wt>) WHERE guid_hu = iv_guid_hu.
      INSERT <ls_wt>-tanum INTO TABLE rt_tanum.
    ENDLOOP.
  ENDMETHOD.


  METHOD cancel_wts.
    " Storno der übergebenen LBs synchron (kein Update Task) mit sofortigem
    " Commit im FB – nach Rückkehr ist die LB aus ORDIM_O weg
    DATA lt_bapiret  TYPE bapirettab.
    DATA lv_severity TYPE bapi_mtype.

    DATA(lt_cancl) = VALUE /scwm/tt_cancl( FOR lv_tanum IN it_tanum ( tanum = lv_tanum ) ).

    CALL FUNCTION '/SCWM/TO_CANCEL'
      EXPORTING
        iv_lgnum       = mv_lgnum
        iv_qname       = sy-uname
        iv_update_task = abap_false
        iv_commit_work = abap_true
        it_cancl       = lt_cancl
      IMPORTING
        et_bapiret     = lt_bapiret
        ev_severity    = lv_severity.

    IF lv_severity CA 'EAX'.
      ROLLBACK WORK.
      /scwm/cl_tm=>cleanup( ).

      " Erste Fehlermeldung (E/A/X) als Text mitgeben
      rs_result = VALUE #( ok = abap_false text = |Severity { lv_severity }| ).
      LOOP AT lt_bapiret ASSIGNING FIELD-SYMBOL(<ls_ret>)
           WHERE type = 'E' OR type = 'A' OR type = 'X'.
        rs_result-text = <ls_ret>-message.
        EXIT.
      ENDLOOP.
      RETURN.
    ENDIF.

    /scwm/cl_tm=>cleanup( ).
    rs_result-ok = abap_true.
  ENDMETHOD.


  METHOD remove_cancelled_wts.
    " Über den Sekundärschlüssel BY_TANUM alle Zuordnungen der stornierten LBs entfernen
    " (Quelle- und Ziel-Zeile), damit eine andere Pool-HU sie nicht nochmal storniert
    LOOP AT it_tanum ASSIGNING FIELD-SYMBOL(<lv_tanum>).
      DELETE mt_wt USING KEY by_tanum WHERE tanum = <lv_tanum>.
    ENDLOOP.
  ENDMETHOD.


  METHOD delete_hu.
    " HU über die Packing-API löschen, Commit je HU.
    " DELETE_HU und SAVE werfen klassische Ausnahmen mit SY-MSG* – Text via MESSAGE INTO.
    " SY-SUBRC sofort sichern: MESSAGE ... INTO und ROLLBACK WORK überschreiben ihn.
    DATA lv_subrc TYPE sy-subrc.
    DATA lv_msg   TYPE string.

    TRY.
        /scwm/cl_wm_packing=>get_instance( IMPORTING eo_instance = DATA(lo_pack) ).

      CATCH /scwm/cx_basics INTO DATA(lx_basics).
        rs_result = VALUE #( ok = abap_false text = |Packing-Instanz: { lx_basics->get_text( ) }| ).
        RETURN.
    ENDTRY.

    " INIT hat klassische Ausnahmen – ohne EXCEPTIONS-Zusatz würde ein Fehler hier
    " den ganzen Lauf mit Kurzdump beenden statt nur diese HU zu überspringen
    lo_pack->init(
      EXPORTING
        iv_lgnum = mv_lgnum
      EXCEPTIONS
        error    = 1
        OTHERS   = 2 ).

    IF sy-subrc <> 0.
      lv_subrc = sy-subrc.
      lv_msg   = get_sy_message_text( ).
      rs_result = VALUE #( ok = abap_false text = |INIT (SY-SUBRC { lv_subrc }): { lv_msg }| ).
      RETURN.
    ENDIF.

    CALL FUNCTION '/SCWM/TO_INIT_NEW'
      EXPORTING
        iv_lgnum = mv_lgnum.

    lo_pack->delete_hu(
      EXPORTING
        iv_hu  = iv_guid_hu
      EXCEPTIONS
        error  = 1
        OTHERS = 2 ).

    IF sy-subrc <> 0.
      lv_subrc = sy-subrc.
      lv_msg   = get_sy_message_text( ).
      ROLLBACK WORK.
      rs_result = VALUE #( ok = abap_false text = |DELETE_HU (SY-SUBRC { lv_subrc }): { lv_msg }| ).
      RETURN.
    ENDIF.

    lo_pack->save(
      EXPORTING
        iv_commit = abap_true
        iv_wait   = abap_true
      EXCEPTIONS
        error     = 1
        OTHERS    = 2 ).

    IF sy-subrc <> 0.
      lv_subrc = sy-subrc.
      lv_msg   = get_sy_message_text( ).
      ROLLBACK WORK.
      rs_result = VALUE #( ok = abap_false text = |SAVE (SY-SUBRC { lv_subrc }): { lv_msg }| ).
      RETURN.
    ENDIF.

    rs_result-ok = abap_true.
  ENDMETHOD.


  METHOD get_sy_message_text.
    " Meldungstext aus SY-MSG* – nur wenn eine Meldung gesetzt ist
    IF sy-msgid IS INITIAL.
      rv_text = 'kein Meldungstext'.
      RETURN.
    ENDIF.

    MESSAGE ID sy-msgid TYPE 'S' NUMBER sy-msgno
      WITH sy-msgv1 sy-msgv2 sy-msgv3 sy-msgv4 INTO rv_text.
  ENDMETHOD.


  METHOD get_ref_date.
    " Referenzdatum der HU fürs Log: CHANGED_AT, Fallback CREATED_AT.
    " Wird nur beim Loggen gebraucht, deshalb nicht schon beim Selektieren konvertiert.
    rv_date = timestamp_to_date( COND #( WHEN is_cand-changed_at IS NOT INITIAL
                                         THEN is_cand-changed_at
                                         ELSE is_cand-created_at ) ).
  ENDMETHOD.


  METHOD timestamp_to_date.
    " Zeitstempel in lokales Datum wandeln
    IF iv_ts IS INITIAL.
      RETURN.
    ENDIF.
    CONVERT TIME STAMP iv_ts TIME ZONE sy-zonlo INTO DATE rv_date.
  ENDMETHOD.


  METHOD log_info.
    WRITE: / |{ sy-datum DATE = USER } { sy-uzeit TIME = USER } INFO : { iv_text }|.
  ENDMETHOD.


  METHOD log_error.
    WRITE: / |{ sy-datum DATE = USER } { sy-uzeit TIME = USER } ERROR: { iv_text }|.
  ENDMETHOD.


  METHOD log_summary.
    WRITE: / |------------------------------------------------------------|.
    log_info( |Zusammenfassung LGNUM { mv_lgnum }{ COND #( WHEN mv_test = abap_true THEN ' (TESTMODUS)' ) }| ).
    log_info( |HUs im Pool (alt genug) ...: { ms_stats-db_selected }| ).
    log_info( |Pässe .....................: { ms_stats-passes }| ).
    log_info( |ohne Zustand ..............: { ms_stats-no_state }| ).
    log_info( |übersprungen (Hier. Best.) : { ms_stats-skipped_hier }| ).
    log_info( |übersprungen (junge LB) ...: { ms_stats-skipped_lb }| ).
    log_info( |LBs storniert .............: { ms_stats-wt_cancelled }| ).
    log_info( |HUs gelöscht ..............: { ms_stats-hu_deleted }| ).
    log_info( |Fehler ....................: { ms_stats-errors }| ).
  ENDMETHOD.

ENDCLASS.


START-OF-SELECTION.
  NEW lcl_hu_cleanup( iv_lgnum     = p_lgnum
                      it_r_huident = s_huid[]
                      iv_days_hu   = p_dhu
                      iv_days_lb   = p_dlb
                      iv_test      = p_test )->run( ).
