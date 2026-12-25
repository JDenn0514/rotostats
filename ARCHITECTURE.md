# Architecture: rotostats

**Run:** `pvm-2026-04-23`
**Branch:** `feature/pvm`
**Date:** 2026-04-23

(Previous run: `zar-2026-04-21` — see git log for prior state)

---

## System Architecture

### Module Structure

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    subgraph API["API Layer (exported functions)"]
        RL["replacement_level()"]
        RFP["replacement_from_prices()"]
        DRP["default_replacement_params"]
        RSD["rate_stat_denominators()"]
        IC["inverse_categories()"]
        SGP["sgp()"]
        SGPD["sgp_denominators()"]
        CRS["convert_rate_stats()"]
        LC["league_config()"]
        LH["league_history()"]
        PAR["par()"]
        ZAA["zaa()"]
        ZAR["zar()"]
        PVM["pvm()"]
        DV["dollar_values()"]
        AKI["adjust_keeper_inflation()"]
        W["Weight constructors\nflat / linear_decay / exp_decay"]
        YW["Year-window helpers\nafter / before / between / last"]
        CS["cal / cal_spec"]
    end

    subgraph S3["S3 Layer (class methods)"]
        S3D["sgp_denominators S3\nprint / names / length / as.double / [ / [["]
        S3LC["league_config S3\nprint / pool_sizes"]
        S3LH["league_history S3\nprint"]
    end

    subgraph REPL_CORE["Replacement Core"]
        RL_BODY["replacement_level() body\nvalidation + seed + loop\nband + cliff + adjustments\nmulti-pos convergence\n+ state-hash cycle detector"]
        RFP_BODY["replacement_from_prices() body\nfilter prices + trim\nper-pos stat means"]
        RL_INT["replacement_internal.R\nformat_replacement_output\ncompute_positional_adjustments\nassert_replacement_output_contract\ncompute_band_indices\ndetect_cliff\ncompute_replacement_stat_line\ninfer_pitcher_roles\nnormalize_name\nassert_zero_sum"]
        RL_PARAMS["replacement_params.R\nRATE_STAT_DENOMINATORS\ndefault_replacement_params\n(10 entries incl. cycle_history_window)"]
    end

    subgraph INVC["Inverse-Categories Lookup"]
        IC_CONST["INVERSE_CATEGORIES\nc(ERA,WHIP,FIP,XFIP,\nSIERA,XERA,BB/9,HR/9)"]
        IC_FN["inverse_categories()\nexported accessor"]
    end

    subgraph CORE["SGP Core Logic"]
        SGP_BODY["sgp() body\nSteps 1-15\ncounting + rate SGP\npool construction\nbaseline derivation"]
        SGPD_BODY["sgp_denominators() body\ncalibration loop\nOLS / gap / SD\nbootstrap CIs"]
    end

    subgraph PAR_LAYER["PAR Layer"]
        PAR_BODY["par() body\nSteps 1–13\nattribute validation\nsgp() delegation\nreplacement subtraction\nband check"]
    end

    subgraph ZAA_LAYER["ZAA Layer"]
        ZAA_BODY["zaa() body\nV1–V7 validation\npool construction\nper-pool z-scores\ntotal_zaa scaling\ndistribution attr"]
        POP_SD[".pop_sd()\npopulation SD\ndenominator n"]
        ZAA_COL[".valuation_output()\nshared output tibble\nzaa_HR / zaa_BB/9"]
    end

    subgraph ZAR_LAYER["ZAR Layer"]
        ZAR_BODY["zar() body\nV1–V3 validation\nzaa() delegation\ndist extraction\nrepl-band z-score\nvectorized subtraction\ntotal_zar"]
    end

    subgraph PVM_LAYER["PVM Layer"]
        PVM_BODY["pvm() body\nV1–V4 validation\nRS computation\ncontrib matrix\nPool[c] computation\n3 rate_pool options\nsum / concentration warns\ntotal_pvm matrix multiply"]
        PVM_CONST["PVM_PITCHER_CATEGORIES\nconstant vector\nclassifies cats for cat_pct=auto"]
    end

    subgraph HELPERS["Internal Helpers"]
        SGPDH["sgp-denominators-helpers.R\nMETADATA_COLS\napply_year_window\ncompute_weight\nexpected_range_normal\nresolve_weight"]
        POOL["pool_sizes()\nin league-config.R"]
        NEWDENOM["new_sgp_denominators()\nin sgp-denominators-s3.R"]
    end

    subgraph PKG["Package Skeleton"]
        PKG_R["rotostats-package.R\n@keywords internal"]
    end

    IC --> IC_FN
    IC_FN --> IC_CONST

    RL --> RL_BODY
    RFP --> RFP_BODY
    DRP --> RL_PARAMS
    RSD --> RL_PARAMS

    RL_BODY --> RL_INT
    RL_BODY --> RL_PARAMS
    RL_BODY --> POOL
    RL_BODY --> SGP_BODY

    RFP_BODY --> RL_INT
    RFP_BODY --> RL_PARAMS

    SGP --> SGP_BODY
    SGPD --> SGPD_BODY
    CRS --> SGPD_BODY

    SGP_BODY --> POOL
    SGP_BODY --> S3D
    SGP_BODY --> CRS

    SGPD_BODY --> SGPDH
    SGPD_BODY --> NEWDENOM
    SGPD_BODY --> CRS
    SGPD_BODY --> IC_FN

    NEWDENOM --> S3D
    S3LC --> POOL
    LC --> S3LC
    LH --> S3LH

    W --> SGPD_BODY
    YW --> SGPD_BODY
    CS --> SGPD_BODY

    PAR --> PAR_BODY
    PAR_BODY --> SGP_BODY
    PAR_BODY --> RL_BODY

    ZAA --> ZAA_BODY
    ZAA_BODY --> POP_SD
    ZAA_BODY --> ZAA_COL
    ZAA_BODY --> IC_CONST
    ZAA_BODY --> POOL

    ZAR --> ZAR_BODY
    ZAR_BODY --> ZAA_BODY
    ZAR_BODY --> RL_BODY
    ZAR_BODY --> IC_CONST

    PVM --> PVM_BODY
    PVM_BODY --> RL_BODY
    PVM_BODY --> IC_CONST
    PVM_BODY --> RL_PARAMS
    PVM_BODY --> PVM_CONST

    PAR -.-> DV
    ZAR -.-> DV
    PVM -.-> DV
    LC -.-> DV
    DV --> AKI

    style IC fill:#1e90ff,stroke:#1565c0,color:#fff
    style IC_FN fill:#1e90ff,stroke:#1565c0,color:#fff
    style IC_CONST fill:#1e90ff,stroke:#1565c0,color:#fff
    style LC fill:#1e90ff,stroke:#1565c0,color:#fff
    style SGPD fill:#1e90ff,stroke:#1565c0,color:#fff
    style SGPD_BODY fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAA fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAA_BODY fill:#1e90ff,stroke:#1565c0,color:#fff
    style POP_SD fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAA_COL fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAR fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAR_BODY fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVM fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVM_BODY fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVM_CONST fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Module | Purpose | Key Dependencies | Changed in This Run |
|--------|---------|-----------------|---------------------|
| `zaa()` | Z-scores above average; per-player per-category z-scores within the rostered pool; internal building block for `zar()` | `INVERSE_CATEGORIES`, `pool_sizes()`, `cli`, `rlang`, `checkmate`, `stats` | No |
| `zar()` | Z-scores above replacement; calls `zaa()` and subtracts per-position replacement-band z-score; SP/RP use separate baselines; `include_raw` flag; `attr(., "units") = "zscore"`, `attr(., "anchor") = "replacement"` | `zaa()`, `replacement_level()`, `INVERSE_CATEGORIES`, `cli`, `rlang`, `checkmate`, `stats` | No |
| `pvm()` | Percentage Valuation Method; per-player proportional pool shares in budget-fraction units; three `rate_pool` modes (`ip_weighted`, `pool_average`, `fixed_baseline`); two `sub_replacement` modes (`clip`, `negative`); `attr(., "units") = "budget_fraction"`, `attr(., "anchor") = "replacement"` | `replacement_level()`, `RATE_STAT_FORMULAS`, `INVERSE_CATEGORIES`, `PVM_PITCHER_CATEGORIES`, `cli`, `rlang`, `checkmate`, `stats` | **YES — new file** |
| `inverse_categories()` | Exported accessor; returns `INVERSE_CATEGORIES` (8-element vector of lower-is-better pitcher ratio stats) | — | No |
| `league_config()` | Constructor; `inverse_categories = NULL` param, `validate_inverse_categories()` helper, new S3 slot, and `print.league_config()` `Inverse:` line | `cli` | No |
| `sgp_denominators()` | Denominator calibration; `NULL` default with three-layer resolution; `config = NULL` arg | `inverse_categories()`, `sgp-denominators-helpers.R` | No |
| `replacement_level()` body | Per-position estimator; boundary-band + state-hash cycle detection loop | `replacement_internal.R`, `replacement_params.R`, `cli`, `checkmate` | No |
| `default_replacement_params` | Exported list of 10 numeric constants (incl. `cycle_history_window = 5L`) | — | No |
| `par()` | PAR computation layer | `sgp.R`, `replacement.R` | No |
| `sgp()` | SGP computation | `sgp-denominators-helpers.R` | No |
| All other modules | Unchanged | — | No |

---

### Function Call Graph

**replacement_level() — state-hash cycle detector (changed in this run):**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    RL["replacement_level()"] --> VA["validate inputs\n32 assertions\n+ assert_int cycle_history_window"]
    RL --> PRES["param resolution\nmodifyList\ncycle_window = params$cycle_history_window"]
    RL --> ROLE["infer_pitcher_roles()\nswingman flag BEFORE role"]
    RL --> INIT["init loop state\nassignment_hash_history = character(0L)"]
    INIT --> LOOP["repeat convergence loop\nmax_iter = 25 passes"]

    LOOP --> SORT["sort pools"]
    LOOP --> BAND["compute_band_indices()\nK_eff = min(K, b/4)"]
    LOOP --> CLIFF["detect_cliff()\nB_lower only"]
    LOOP --> STATLINE["compute_replacement_stat_line()"]
    LOOP --> ADJ["compute_positional_adjustments()\nzero-sum enforced"]
    LOOP --> MPOS["multi-pos reassign\nhighest_par only"]

    MPOS --> H1["H1: primary convergence\nassignments_converged AND stats_converged"]
    MPOS --> H2["H2: hash cycle check\nnew_hash %in% assignment_hash_history"]
    MPOS --> H3["H3: advance pass\npush hash to ring buffer\ntail() eviction at cycle_window"]
    MPOS --> H4["H4: max_iter guard\nif pass >= max_iter break"]

    H1 -->|"converged=TRUE"| DONE["break"]
    H2 -->|"converged=TRUE"| DONE
    H4 -->|"converged=FALSE"| DONE

    DONE --> WARN["cli_warn\nconvergence_not_reached\nonly when not converged"]
    RL --> FMT["format_replacement_output()"]
    RL --> CHK["assert_replacement_output_contract()"]

    style RL fill:#1e90ff,stroke:#1565c0,color:#fff
    style VA fill:#1e90ff,stroke:#1565c0,color:#fff
    style PRES fill:#1e90ff,stroke:#1565c0,color:#fff
    style INIT fill:#1e90ff,stroke:#1565c0,color:#fff
    style H2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style H3 fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Function / Block | Purpose | Key Dependencies | Changed |
|---|---|---|---|
| Parameter validation | Merges user overrides; `checkmate::assert_int(cycle_history_window, lower=2L, upper=50L)` | `checkmate` | Yes |
| Loop init | Removed `old_old_assignments`; added `assignment_hash_history`, `cycle_window` | base R | Yes |
| H1: primary convergence | `assignments_converged && stats_converged` — unchanged | — | No |
| H2: hash cycle detection | `new_hash %in% assignment_hash_history`; sets `converged=TRUE; break` | base R | Yes — replaces 2-lag |
| H3: advance pass | Push hash, evict via `tail()`, rotate `old_assignments`; removes `old_old_assignments` rotation | base R | Yes |
| H4: max_iter guard | `if (pass >= max_iter) break` — unchanged | — | No |
| `default_replacement_params` | 10th entry `cycle_history_window = 5L` added | — | Yes |

**sgp() call graph:**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    A["sgp()"] --> B["Step 1: normalize column names"]
    A --> C["Step 2–5: validate rate_conversion"]
    A --> D["Step 6: validate league_history / config"]
    A --> E["Step 7: derive scored_cats"]
    A --> F["Step 8: warn missing columns"]
    A --> G["Step 9: handle SVHD"]
    A --> H["Step 10: baseline year + avg_ERA/WHIP/AVG"]
    A --> I["Step 11: pool constants"]
    A --> J["Steps 13–14: compute SGP columns"]
    A --> K["Step 15: assemble data frame"]

    C --> C1["cli_abort\nrotostats_error_invalid_rate_conversion"]
    C --> C2["cli_abort\nrotostats_error_not_implemented"]
    C --> C3["convert_rate_stats() — delegate"]

    D --> D1["cli_abort\nrotostats_error_missing_config_field"]
    D --> D2["cli_abort\nrotostats_error_missing_required_column"]

    F --> F1["cli_warn\nrotostats_warning_missing_category_column"]
    J --> J5a["cli_warn\nrotostats_warning_zero_playing_time"]

    G --> G1["rlang::inform .frequency=once"]

    H --> H1["stats::weighted.mean ERA/WHIP"]
    H --> H2["stats::weighted.mean AVG"]
    H --> H3["cli_inform baseline year used"]

    I --> I1["pool_sizes(league_config)"]
    I --> I2["order + head — pitcher pool"]
    I --> I3["order + head — hitter pool"]

    J --> J1["vectorized division counting cats"]
    J --> J2["blended ERA formula vectorized"]
    J --> J3["blended WHIP formula vectorized"]
    J --> J4["blended AVG formula sign flip"]
    J --> J5["cli_warn\nrotostats_warning_zero_playing_time\nzero IP/AB"]

    K --> K1["as.data.frame sgp_cols"]
    K --> K2["rowSums na.rm=FALSE"]

    style A fill:#1e90ff,stroke:#1565c0,color:#fff
    style B fill:#1e90ff,stroke:#1565c0,color:#fff
    style C fill:#1e90ff,stroke:#1565c0,color:#fff
    style C1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style F fill:#1e90ff,stroke:#1565c0,color:#fff
    style F1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style J fill:#1e90ff,stroke:#1565c0,color:#fff
    style J5 fill:#1e90ff,stroke:#1565c0,color:#fff
    style J5a fill:#1e90ff,stroke:#1565c0,color:#fff
```

**par() call graph:**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    PAR["par()"] --> S1["Step 1: validate replacement attrs\nprojections + config non-NULL\ncli_abort rotostats_error_missing_replacement_attrs"]
    PAR --> S1B["Step 1b: validate replacement_stats\ncategory coverage check\ncli_abort rotostats_error_category_mismatch"]
    PAR --> S2["Step 2: extract position_assignments\nreplacement_stats, band_width"]
    PAR --> S3["Step 3: unpack baseline list\nbaseline_era / whip / avg"]
    PAR --> S4["Step 4: sgp() on full projections"]
    PAR --> S5["Step 5: sgp() on combined frame\n(players + replacement rows)"]
    PAR --> S6["Step 6: validate category name\nconsistency (setequal)\ncli_abort rotostats_error_category_mismatch"]
    PAR --> S7["Step 7: build position x category\nreplacement SGP lookup"]
    PAR --> S8["Step 8: match() player positions\nO(n) lookup"]
    PAR --> S9["Step 9: vectorized PAR subtraction\nlapply over categories"]
    PAR --> S10["Step 10: total_par = rowSums\nna.rm = TRUE"]
    PAR --> S11["Step 11: band calibration check\ncli_warn rotostats_warning_band_check"]
    PAR --> S12["Step 12: assemble output\n(optionally prepend raw SGP)"]
    PAR --> S13["Step 13: attach attributes\nreplacement_sgp / units / anchor"]

    S4 --> SGP1["sgp() call #1\nfull player pool"]
    S5 --> SGP2["sgp() call #2\ncombined players + replacement"]

    S11 --> MEDIAN["stats::median(band_total_par)"]

    style PAR fill:#1e90ff,stroke:#1565c0,color:#fff
    style S1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S1B fill:#1e90ff,stroke:#1565c0,color:#fff
    style S4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S5 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S9 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S11 fill:#1e90ff,stroke:#1565c0,color:#fff
```

**zaa() call graph (new in this run):**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    ZAA["zaa()"] --> V1["V1: parameter membership\nassert_choice pitcher_pool\nhitter_pool weight_method\nrotostats_error_invalid_parameter"]
    ZAA --> V2["V2: replacement attr extraction\nprojections + config + stat_units\nrotostats_error_missing_replacement_attrs\nrotostats_error_stat_units_mismatch"]
    ZAA --> V3["V3: arg superseding\nworking_stats / working_config\ncli_inform unrestricted-pool notice"]
    ZAA --> V4["V4: working_stats shape\ndata.frame check\ncategory column check\nIP / AB presence check\nrotostats_error_not_data_frame\nrotostats_error_missing_column\nrotostats_error_wrong_column_type"]
    ZAA --> V5["V5: category_weight shape\nassert_numeric named\nrotostats_error_invalid_parameter"]
    ZAA --> V6B["V6b: pool construction\nposition_assignments (named vec or df)\nhitter positional vs combined\npitcher split vs combined vs none\npool_labels per player"]
    ZAA --> V7["V7: combined-pool warning\nweight_method != none\npitcher_pool == combined\ncategory_weight NULL\nrotostats_warning_auto_weight_combined_pool"]

    V6B --> PLOOP["per-pool per-category loop"]

    PLOOP --> CNTSTAT["counting stat path\nmean_c / pop_sd_c\n(cat - mean) / sd\nz=0 when sd=0"]
    PLOOP --> RATESTAT["rate stat path\nINVERSE_CATEGORIES negated\nAVG not negated\nz_raw * IP or AB = z_vol"]

    RATESTAT --> ZVOL["zero-vol check\nrotostats_warning_zero_playing_time\nset z_raw to NA"]
    RATESTAT --> RESTD["re-standardize\npop_sd(z_vol) = sd_vol_c\nfinal_z = z_vol / sd_vol_c"]

    PLOOP --> DISTATTR["distribution attr\nnested (positional) or\nflat (combined)\nsd_vol present for rate stats only"]

    ZAA --> ROWSUM["total_zaa = rowSums\nna.rm=FALSE"]
    ZAA --> WMETHOD["weight_method / category_weight\nper-pool multiplier on total_zaa only\nn_pos_cats / n_hitter_cats"]
    ZAA --> OUTPUT["output data.frame\nplayer_id + zaa_CAT + total_zaa\nattr units=zscore anchor=average\nattr distribution"]

    style ZAA fill:#1e90ff,stroke:#1565c0,color:#fff
    style V1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V3 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V5 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V6B fill:#1e90ff,stroke:#1565c0,color:#fff
    style V7 fill:#1e90ff,stroke:#1565c0,color:#fff
    style PLOOP fill:#1e90ff,stroke:#1565c0,color:#fff
    style CNTSTAT fill:#1e90ff,stroke:#1565c0,color:#fff
    style RATESTAT fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZVOL fill:#1e90ff,stroke:#1565c0,color:#fff
    style RESTD fill:#1e90ff,stroke:#1565c0,color:#fff
    style DISTATTR fill:#1e90ff,stroke:#1565c0,color:#fff
    style ROWSUM fill:#1e90ff,stroke:#1565c0,color:#fff
    style WMETHOD fill:#1e90ff,stroke:#1565c0,color:#fff
    style OUTPUT fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Function / Block | Purpose | Key Dependencies | Changed |
|---|---|---|---|
| `zaa()` entry | Orchestrates V1–V7 validation, pool construction, z-score loop, output assembly | `cli`, `rlang`, `checkmate`, `stats` | **YES — new** |
| V1: parameter membership | `assert_choice` guards for `pitcher_pool`, `hitter_pool`, `weight_method`; skipped for default values via `!missing()` | `checkmate`, `cli`, `rlang` | **YES — new** |
| V2: replacement attrs | Extracts `projections`, `config`, `stat_units` from `replacement`; aborts if missing or stat_units wrong | `cli`, `rlang` | **YES — new** |
| V3: arg superseding | Sets `working_stats`/`working_config` from replacement or explicit args; emits unrestricted-pool inform | `cli` | **YES — new** |
| V4: shape checks | data.frame, category column presence, IP/AB presence, numeric type per category | `cli`, `rlang` | **YES — new** |
| V6b: pool construction | Builds `pool_labels` per player from `position_assignments` (named vec or df) or `pos_eligibility`; applies `hitter_pool` and `pitcher_pool` semantics | `stats::setNames` | **YES — new** |
| V7: combined-pool warning | Fires when auto-weights are applied to a combined pitcher pool with differing SP/RP category counts | `cli`, `rlang` | **YES — new** |
| Per-pool z-score loop | Iterates unique pool labels × categories; counting path uses pop mean/SD; rate path uses volume-weight + re-standardization | `.pop_sd()`, `INVERSE_CATEGORIES` | **YES — new** |
| `.pop_sd()` | Population SD with denominator n (never `stats::sd()`); used for both counting and rate re-standardization | base R | **YES — new** |
| `distribution` attr assembly | Nested (pool → category) when positional; flat (category only) when combined; `sd_vol` present for rate stats only | — | **YES — new** |
| `total_zaa` scaling | `rowSums(na.rm=FALSE)`; per-pool multiplier from `weight_method` or `category_weight`; only `total_zaa` is scaled, per-category columns never touched | — | **YES — new** |

**zar() call graph (new in this run):**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    ZAR["zar()"] --> V1["V1: include_raw type check\n!missing guard\nrotostats_error_invalid_parameter"]
    ZAR --> V2["V2: attr extraction\nprojections + config non-NULL\nrotostats_error_missing_replacement_attrs"]
    ZAR --> V3["V3: multi_pos=all guard\nrotostats_error_multi_pos_all_unsupported"]
    ZAR --> S1["Step 1: call zaa()\nforwards pitcher_pool\nhitter_pool category_weight\nweight_method ..."]
    S1 --> ZAA_INNER["zaa() — all V1–V7 validation\npool z-scores\ndistribution attr"]
    ZAR --> S2["Step 2: extract distribution\nper-position replacement-band\nz-score computation\ncounting / AVG / INVERSE paths"]
    S2 --> DIST["attr(zaa_result, 'distribution')\nnested or flat\nbased on pool settings"]
    S2 --> REPL_STATS["replacement$replacement_stats\none row per position\nband-average stat line"]
    ZAR --> S3["Step 3: player position lookup\nposition_assignments\nnnamed vec or df\nplayer_id or row fallback"]
    ZAR --> S4["Step 4: vectorized subtraction\nrepl_z_matrix\nzar = zaa - repl_z\nno row-wise player loop"]
    ZAR --> S5["Step 5: total_zar\nrowSums na.rm=FALSE"]
    ZAR --> S6["Step 6: assemble output\ninclude_raw ordering\nzaa_* before zar_*"]
    ZAR --> S7["Step 7: attach attrs\nunits=zscore\nanchor=replacement"]

    style ZAR fill:#1e90ff,stroke:#1565c0,color:#fff
    style V1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V3 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style ZAA_INNER fill:#1e90ff,stroke:#1565c0,color:#fff
    style S2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style DIST fill:#1e90ff,stroke:#1565c0,color:#fff
    style REPL_STATS fill:#1e90ff,stroke:#1565c0,color:#fff
    style S4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S7 fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Function / Block | Purpose | Key Dependencies | Changed |
|---|---|---|---|
| `zar()` entry | Orchestrates V1–V3 own validation, delegates V4+ to `zaa()`; extracts distribution; computes replacement z-scores; vectorized subtraction; output assembly | `cli`, `rlang`, `checkmate`, `stats`, `zaa()` | No |
| V1: `include_raw` check | `!missing(include_raw)` guard + `checkmate::assert_flag`; explicit-path only | `checkmate`, `cli`, `rlang` | No |
| V2: attr extraction | `attr(replacement, "projections")` / `"config"` non-NULL check; fires before any `replacement$…` access | `cli`, `rlang` | No |
| V3: `multi_pos = "all"` guard | Aborts with `rotostats_error_multi_pos_all_unsupported`; fires after V2 (needs valid object) | `cli`, `rlang` | No |
| Step 1: `zaa()` call | Forwards all four pool/weight parameters; `zaa()` performs all remaining validation | `zaa()` | No |
| Step 2: replacement z-score | Per-position loop over `replacement_stats`; nested vs flat `distribution` path; counting / AVG / INVERSE_CATEGORIES formula branches; degenerate SD → 0 guard; volume-weight for rate stats (IP / AB) | `INVERSE_CATEGORIES`, `stats::setNames` | No |
| Step 3: position lookup | Normalizes `position_assignments` (named vec or df); matches by `player_id` if present, else row order | base R | No |
| Step 4: vectorized subtraction | `vapply` over categories (not players) to build `repl_z_matrix`; single matrix subtraction | base R | No |
| Step 7: output attrs | `attr(result, "units") = "zscore"`, `attr(result, "anchor") = "replacement"` | base R | No |

**pvm() call graph (new in this run):**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    PVM["pvm()"] --> V1["V1: attr extraction\nprojections + config non-NULL\nrotostats_error_missing_replacement_attrs"]
    PVM --> V2["V2: stat_units check\nstat_units == raw_projected\nrotostats_error_stat_units_mismatch"]
    PVM --> V3["V3: multi_pos=all guard\nrotostats_error_multi_pos_all_unsupported"]
    PVM --> V4["V4: param type checks\ninclude_raw (assert_flag)\nrate_pool enum\nsub_replacement enum\nbaseline (numeric + named)\nrotostats_error_invalid_parameter"]
    PVM --> S1["Step 1: extract inputs\nscored_cats, rate_stat_registry\ninverse_cats, ip_cats, ab_cats\nvalidate baseline names\nposition_assignments\nrostered_proj\nRS[c] position-weighted mean"]
    PVM --> S2["Step 2: fixed_baseline check\nrate stats without baseline entry\nrotostats_error_missing_config_field"]
    PVM --> S3["Step 3: resolve cat_pct\nauto / equal / named-numeric\nnames coverage check before sum\nrotostats_error_category_mismatch\nrotostats_error_cat_pct_sum"]
    PVM --> S4["Step 4: above-repl contrib\nraw_contrib = sign-adjusted\ncontrib = clip or negative\nvectorized column-wise"]
    PVM --> S5A["Step 5a: volume vectors\nw_IP = IP/mean_IP\nw_AB = AB/mean_AB\ndegenerate fallback to 1.0"]
    PVM --> S5B["Step 5b: Pool + contrib_vol\n3 rate_pool branches:\nip_weighted / pool_average / fixed_baseline"]

    S5B --> RPA["ip_weighted:\ncontrib_vol = contrib * w_vol\nPool = colSums(contrib_vol)"]
    S5B --> RPB["pool_average (Zola):\nex = IP*(mean_pool - stat)/scale\nPool = sum(pmax(ex,0))\ncontrib_vol = pmax(ex,0) or ex"]
    S5B --> RPC["fixed_baseline:\nex = IP*(bl - stat)/scale\nPool = sum(pmax(ex,0))\ncontrib_vol = pmax(ex,0) or ex"]

    PVM --> S5C["Step 5c: zero-pool check\nPool <= 0 any category\nrotostats_error_zero_pool"]
    PVM --> S6["Step 6: pvm_mat\npvm[i,c] = contrib_vol[i,c] / Pool[c]\nvectorized column division"]
    PVM --> S7["Step 7: sum invariant\nclip: colSums(pvm_mat)\nneg: colSums(pvm_mat*(pvm_mat>0))\nrotostats_warning_pvm_sum"]
    PVM --> S8["Step 8: concentration check\nany pvm_mat > 0.25\nrotostats_warning_pvm_concentration"]
    PVM --> S9["Step 9: total_pvm\nNA-zero-fill pvm_mat\npvm_mat_nona %*% cat_weights"]
    PVM --> S10["Step 10: assemble output\npvm_[CAT] + total_pvm\ncontrib_[CAT] when include_raw"]
    PVM --> S11["Step 11: output attrs\nunits = budget_fraction\nanchor = replacement"]

    style PVM fill:#1e90ff,stroke:#1565c0,color:#fff
    style V1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V3 fill:#1e90ff,stroke:#1565c0,color:#fff
    style V4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S3 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S5A fill:#1e90ff,stroke:#1565c0,color:#fff
    style S5B fill:#1e90ff,stroke:#1565c0,color:#fff
    style RPA fill:#1e90ff,stroke:#1565c0,color:#fff
    style RPB fill:#1e90ff,stroke:#1565c0,color:#fff
    style RPC fill:#1e90ff,stroke:#1565c0,color:#fff
    style S5C fill:#1e90ff,stroke:#1565c0,color:#fff
    style S6 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S7 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S8 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S9 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S10 fill:#1e90ff,stroke:#1565c0,color:#fff
    style S11 fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Function / Block | Purpose | Key Dependencies | Changed |
|---|---|---|---|
| `pvm()` entry | Orchestrates V1–V4 validation + 11 algorithm steps; three `rate_pool` branches; NA-safe `total_pvm` via zero-fill before matrix multiply | `cli`, `rlang`, `checkmate`, `stats`, `RATE_STAT_FORMULAS`, `INVERSE_CATEGORIES` | **YES — new file** |
| V1: attr extraction | `projections`/`config` non-NULL guard; fires before any other check; `replacement_from_prices` objects have NULL `projections` and are explicitly rejected | `cli`, `rlang` | **YES — new** |
| V2: `stat_units` check | `identical(stat_units, "raw_projected")`; only `raw_projected` accepted by `pvm()` | `cli`, `rlang` | **YES — new** |
| V3: `multi_pos = "all"` guard | Identical pattern to `zar()` V3; fires after attr check but before any computation | `cli`, `rlang` | **YES — new** |
| V4: param type checks | `checkmate::assert_flag(include_raw)`; enum checks for `rate_pool` and `sub_replacement`; `is.numeric + !is.null(names)` for `baseline` | `checkmate`, `cli`, `rlang` | **YES — new** |
| Step 1: input extraction | `scored_cats`, `rate_stat_registry` (RATE_STAT_FORMULAS), `ip_cats`/`ab_cats` via denominator_col lookup, `inverse_cats` (config or package default); position-weighted RS[c] per hitter/pitcher category; `position_assignments` normalization; `rostered_proj` mask | `RATE_STAT_FORMULAS`, `INVERSE_CATEGORIES`, `stats::setNames` | **YES — new** |
| Step 2: fixed_baseline completeness | Per-rate-stat check that `baseline[cat]` is non-NULL; aborts with `rotostats_error_missing_config_field` listing missing categories | `cli`, `rlang` | **YES — new** |
| Step 3: `cat_pct` resolution | String paths (`"auto"` / `"equal"`) and named-numeric path; names coverage check fires before sum check; `PVM_PITCHER_CATEGORIES` used for auto-split | `PVM_PITCHER_CATEGORIES`, `stats::setNames`, `cli`, `rlang` | **YES — new** |
| Step 4: contrib matrix | Sign-aware vectorized subtraction per category; `pmax(raw_contrib, 0)` for clip; retains sign for negative | `INVERSE_CATEGORIES`, base R | **YES — new** |
| Steps 5a–5c: Pool[c] | `ip_weighted`: volume-weighted `colSums`; `pool_average`: extras = `IP*(mean_pool-stat)/scale` or `AB*(stat-mean_pool)`, Pool = `sum(pmax(ex,0))`; `fixed_baseline`: same formula using user constant; zero-pool check fires before division | `RATE_STAT_FORMULAS`, base R | **YES — new (Cycle 2 fix: `sum(pmax(ex,0))` prevents zero-pool from mean-cancellation)** |
| Steps 6–7: pvm_mat + invariant | Column-wise division; mode-aware sum check; `colSums(pvm_mat)` clip vs `colSums(pvm_mat*(pvm_mat>0))` negative | base R | **YES — new** |
| Step 8: concentration warning | `any(pvm_mat > 0.25)` threshold | `cli` | **YES — new** |
| Step 9: `total_pvm` | NA-zero-fill `pvm_mat` copy → `%*% cat_weights`; original `pvm_mat` with NAs preserved for output columns (Cycle 1 fix) | base R | **YES — new (Cycle 1 fix)** |
| Steps 10–11: output assembly | `pvm_[CAT]` + `total_pvm`; `contrib_[CAT]` prepended when `include_raw = TRUE`; `units = "budget_fraction"`, `anchor = "replacement"` | base R | **YES — new** |

**sgp_denominators() call graph (changed in previous run — three-layer resolution):**

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    SD["sgp_denominators()"] --> SD1["validate inputs"]
    SD --> SD2["infer / validate scoring_categories"]
    SD --> SDCFG["validate config arg\nrotostats_error_invalid_parameter"]
    SD --> SDLYR["three-layer resolution"]
    SD --> SD3["build year sets + weight fns"]
    SD --> SD4["denominator loop per category"]
    SD --> SD5["bootstrap CIs (optional)"]
    SD --> SD6["new_sgp_denominators()"]

    SDLYR --> L1{"inverse_categories\nnon-NULL?"}
    L1 -->|"yes"| L1A["Layer 1: user override\nupcase + dedup + membership check\nrotostats_error_invalid_inverse_categories"]
    L1 -->|"no"| L2{"config non-NULL\nAND config$inverse_categories\nnon-NULL?"}
    L2 -->|"yes"| L2A["Layer 2: inherit from config\n(already validated at construction)"]
    L2 -->|"no"| L3["Layer 3: package default\nintersect(scoring_categories,\ninverse_categories())"]

    L1A --> INFO["cli_inform (once)\n'Effective inverse categories: ...\n(user override / from config /\npackage default)'"]
    L2A --> INFO
    L3 --> INFO

    SD4 --> SD4a["apply_year_window()"]
    SD4 --> SD4b["compute_weight()"]
    SD4 --> SD4c["OLS: stats::lm()"]
    SD4 --> SD4d["gap / trimmed_gap"]
    SD4 --> SD4e["sd: expected_range_normal()"]

    style SD fill:#1e90ff,stroke:#1565c0,color:#fff
    style SDCFG fill:#1e90ff,stroke:#1565c0,color:#fff
    style SDLYR fill:#1e90ff,stroke:#1565c0,color:#fff
    style L1 fill:#1e90ff,stroke:#1565c0,color:#fff
    style L1A fill:#1e90ff,stroke:#1565c0,color:#fff
    style L2 fill:#1e90ff,stroke:#1565c0,color:#fff
    style L2A fill:#1e90ff,stroke:#1565c0,color:#fff
    style L3 fill:#1e90ff,stroke:#1565c0,color:#fff
    style INFO fill:#1e90ff,stroke:#1565c0,color:#fff
```

| Function / Block | Purpose | Key Dependencies | Changed |
|---|---|---|---|
| `inverse_categories()` | New exported accessor; returns `INVERSE_CATEGORIES` (8-element vector) | — | **YES — new** |
| Config validation guard | Aborts with `rotostats_error_invalid_parameter` if `config` is non-NULL and not `league_config` class | base R | **YES — new** |
| Layer-1 resolution | Non-NULL `inverse_categories` arg: upcase + dedup + membership check vs. `scoring_categories` | base R, `cli` | **YES — replaces old block** |
| Layer-2 resolution | Config non-NULL and `config$inverse_categories` non-NULL: inherit from config verbatim | `league_config` S3 | **YES — new** |
| Layer-3 resolution | Fallback: `intersect(scoring_categories, inverse_categories())` — preserves ERA/WHIP legacy behavior | `inverse_categories()` | **YES — replaces old default** |
| `cli_inform` source attribution | One-shot message naming effective set and its source (user override / from config / package default) | `cli` | **YES — updated wording** |

---

### Data Flow

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    IN1["league_history\nteam_season data"]
    IN2["league_config\nn_teams roster_slots"]
    IN3["projections\nper-player data frame"]
    PARAMS["replacement_params\nincl. cycle_history_window"]

    IN1 --> SD["sgp_denominators()"]
    IN2 --> SD
    IN4["league_config (optional)\nconfig$inverse_categories\nfor Layer-2 resolution"] --> SD
    IC_PKG["inverse_categories()\nINVERSE_CATEGORIES\nLayer-3 fallback"] --> SD
    SD --> DENOM["sgp_denominators S3 object\nnamed denominator vector\nrate_conversion attr"]

    IN2 --> RL["replacement_level()"]
    IN3 --> RL
    PARAMS --> RL

    RL --> PARVAL["validate cycle_history_window\nassert_int [2L, 50L]"]
    PARVAL --> INIT["init ring buffer\nassignment_hash_history = character(0L)\ncycle_window resolved"]

    INIT --> ITER["repeat loop\npass 1..max_iter"]
    ITER --> SORTBAND["sort + band + cliff\nstat line computation"]
    SORTBAND --> ADJ["positional adjustments\nzero-sum enforced"]
    ADJ --> REASSIGN["multi-pos reassign\nhighest_par only"]

    REASSIGN --> HASH["compute new_hash\npaste(sorted names, assignments)"]
    HASH --> PCONV{"assignments_converged\nAND stats_converged?"}
    PCONV -->|"yes"| CONV["converged = TRUE\nbreak"]
    PCONV -->|"no"| HCHECK{"new_hash %in%\nassignment_hash_history?"}
    HCHECK -->|"yes"| CONV
    HCHECK -->|"no"| PUSHBUF["push hash\ntail() eviction\nincrement pass"]
    PUSHBUF --> MCHECK{"pass >= max_iter?"}
    MCHECK -->|"yes"| NOTCONV["converged = FALSE\nbreak"]
    MCHECK -->|"no"| ITER

    NOTCONV --> CWARN["cli_warn\nrotostats_warning_convergence_not_reached"]
    CONV --> ROUT["replacement_level S3 output\nreplacement_stats\npositional_adjustments\ncliff_metric\nparams + attributes\n(projections, config,\nposition_assignments)"]
    CWARN --> ROUT

    ROUT --> PAR["par()"]
    DENOM --> PAR
    IN1 --> PAR

    PAR --> SGP2A["sgp() call #1\nfull player projections"]
    PAR --> COMBINED["combined frame\n(players + replacement rows)"]
    COMBINED --> SGP2B["sgp() call #2\ncombined frame"]
    SGP2B --> REPL_SGP["replacement SGP\nper position per category"]

    SGP2A --> PARSUB["vectorized subtraction\npar_[cat] = sgp_[cat] - repl_sgp[pos, cat]"]
    REPL_SGP --> PARSUB

    PARSUB --> TOTAL_PAR["total_par = rowSums(par_[cat])"]
    TOTAL_PAR --> BANDCHECK{"band check:\nmedian(band_total_par)\nexceeds boundary_threshold?"}
    BANDCHECK -- yes --> WARN["cli_warn\nrotostats_warning_band_check"]
    BANDCHECK -- no --> PAROUT["data.frame\npar_[CAT] + total_par\nattr: replacement_sgp\nunits = 'sgp'\nanchor = 'replacement'"]
    WARN --> PAROUT

    ROUT --> PVM_DF["pvm()"]
    IN5["rate_pool option\ncat_pct\nsub_replacement\nbaseline (optional)"] --> PVM_DF

    PVM_DF --> CONTRIB["contrib matrix\nRS[c] - PS or PS - RS[c]\nclip or retain negative"]
    CONTRIB --> POOLC{"rate_pool?"}
    POOLC -- ip_weighted --> POOL_IW["Pool = colSums\n(contrib * w_vol)\nw = IP/mean_IP or AB/mean_AB"]
    POOLC -- pool_average --> POOL_PA["Pool = sum(pmax(ex,0))\nex = IP*(mean_pool-stat)/scale"]
    POOLC -- fixed_baseline --> POOL_FB["Pool = sum(pmax(ex,0))\nex = IP*(baseline-stat)/scale"]

    POOL_IW --> PVM_MAT["pvm[i,c] = contrib_vol[i,c] / Pool[c]"]
    POOL_PA --> PVM_MAT
    POOL_FB --> PVM_MAT

    PVM_MAT --> PVMTOT["total_pvm = pvm_mat_nona %*% cat_weights\n(NA-zero-fill before multiply)"]
    PVMTOT --> PVMOUT["data.frame\npvm_[CAT] + total_pvm\n(+ contrib_[CAT] if include_raw)\nattr: units=budget_fraction\nanchor=replacement"]

    style IN4 fill:#1e90ff,stroke:#1565c0,color:#fff
    style IC_PKG fill:#1e90ff,stroke:#1565c0,color:#fff
    style HASH fill:#1e90ff,stroke:#1565c0,color:#fff
    style HCHECK fill:#1e90ff,stroke:#1565c0,color:#fff
    style PUSHBUF fill:#1e90ff,stroke:#1565c0,color:#fff
    style CONV fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVM_DF fill:#1e90ff,stroke:#1565c0,color:#fff
    style IN5 fill:#1e90ff,stroke:#1565c0,color:#fff
    style CONTRIB fill:#1e90ff,stroke:#1565c0,color:#fff
    style POOLC fill:#1e90ff,stroke:#1565c0,color:#fff
    style POOL_IW fill:#1e90ff,stroke:#1565c0,color:#fff
    style POOL_PA fill:#1e90ff,stroke:#1565c0,color:#fff
    style POOL_FB fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVM_MAT fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVMTOT fill:#1e90ff,stroke:#1565c0,color:#fff
    style PVMOUT fill:#1e90ff,stroke:#1565c0,color:#fff
```

---

## Module Reference Table

| Module / Function | Purpose | Key Dependencies | Changed in This Run |
|---|---|---|---|
| `R/pvm.R` — `pvm()` | Percentage Valuation Method; per-player proportional pool shares in `budget_fraction` units; three `rate_pool` modes; `sub_replacement = "clip"` or `"negative"`; `cat_pct` for total weighting; emits `rotostats_warning_pvm_concentration` (>0.25 share) and `rotostats_warning_pvm_sum` (invariant violation); `attr(., "units") = "budget_fraction"`, `attr(., "anchor") = "replacement"` | `replacement_level()`, `RATE_STAT_FORMULAS`, `INVERSE_CATEGORIES`, `PVM_PITCHER_CATEGORIES`, `cli`, `rlang`, `checkmate`, `stats` | **YES — new file** |
| `R/zar.R` — `zar()` | Z-scores above replacement; calls `zaa()` internally and subtracts per-position replacement-band z-score; SP/RP always use separate baselines; `include_raw` flag prepends `zaa_*` columns; `attr(., "units") = "zscore"`, `attr(., "anchor") = "replacement"` | `zaa()`, `INVERSE_CATEGORIES`, `cli`, `rlang`, `checkmate`, `stats::setNames` | No |
| `R/zaa.R` — `zaa()` | Z-scores above average; per-player per-category z-scores vs within-position mean; pool-definition semantics (positional vs combined for hitters, split/combined/none for pitchers); `attr(result, "distribution")` stores per-pool per-category `{mean, sd, sd_vol?}`; internal building block for `zar()` | `INVERSE_CATEGORIES` constant, `cli`, `rlang`, `checkmate`, `stats::setNames` | No |
| `R/zaa.R` — `.pop_sd()` | Population SD helper (denominator n, never `stats::sd()`); used for both counting-stat z-scores and rate-stat re-standardization | base R | No |
| `R/valuation-output.R` — `.valuation_output()` | Builds the shared output tibble for `sgp()`, `zaa()`, `zar()`, `par()`, `pvm()`; see `?valuation_output` |
| `R/par.R` — `par()` | Per-player PAR (Points Above Replacement) in SGP units; delegates all SGP computation to `sgp()`, subtracts position-specific replacement SGP, applies band calibration check | `sgp.R`, `replacement.R` (produces `replacement` arg), `cli`, `stats` | No |
| `R/dollar-values.R` — `dollar_values()` | Auction prices from `par()`, `zar()`, and `pvm()` output; divides each side's budget in proportion to positive value, $1 minimum; see the Dollar Values section | `valuation-output.R` (layout), `league-config.R`, `cli`, `tibble` | **YES — new file** |
| `R/keeper-inflation.R` — `adjust_keeper_inflation()` | Marks keepers and reprices open players for the money left after keeper salaries; called by `dollar_values(keepers = )` | `dollar-values.R`, `league-config.R`, `cli` | **YES — new file** |
| `R/replacement.R` — `replacement_level()` | Per-position replacement-level estimator; boundary-band + state-hash cycle detection loop | `replacement_internal.R`, `replacement_params.R`, `league-config.R`, `sgp.R`, `cli`, `checkmate`, `rlang`, `stats`, `stringi` | No |
| `R/replacement.R` — `replacement_from_prices()` | Price-based replacement estimator; no projections or band computation | `replacement_internal.R`, `cli`, `checkmate`, `rlang`, `stringi` | No |
| `R/replacement_internal.R` — `format_replacement_output()` | Constructs the 7-element output list; called by both exported functions | Base R | No |
| `R/replacement_internal.R` — `compute_positional_adjustments()` | Computes scarcity premiums via fvarz/sgp/dollar/posblend; enforces zero-sum | `cli`, `rlang` | No |
| `R/replacement_internal.R` — `assert_replacement_output_contract()` | Final validation of the complete output object before return | `cli` | No |
| `R/replacement_internal.R` — other internal helpers | `compute_band_indices()`, `detect_cliff()`, `compute_replacement_stat_line()`, `infer_pitcher_roles()`, `normalize_name()`, `compute_zscores()`, `assert_zero_sum()`, `compute_par_at_pos()`, `detect_kde_trough()` | `stats`, `stringi` | No |
| `R/replacement_params.R` — `default_replacement_params` | Exported list of **10** numeric constants (was 9); 10th is `cycle_history_window = 5L` | — | **YES** |
| `R/replacement_params.R` — `rate_stat_denominators()` | Returns `RATE_STAT_DENOMINATORS` named character vector; 17 built-in entries including BABIP | — | No |
| `R/inverse-categories.R` — `inverse_categories()` | New exported accessor; returns `INVERSE_CATEGORIES` (`c("ERA","WHIP","FIP","XFIP","SIERA","XERA","BB/9","HR/9")`); Layer-3 fallback for `sgp_denominators()` | — | **YES — new file** |
| `R/sgp.R` — `sgp()` | Per-player SGP converter; called internally by `replacement_level()` when `sort_by = "sgp"` and twice inside `par()` | `sgp_denominators` S3, `pool_sizes()`, `cli`, `rlang`, `stats` | No |
| `R/sgp-denominators.R` — `sgp_denominators()` | Calibrates per-category SGP denominators; `inverse_categories` default changed from `c("ERA","WHIP")` to `NULL` with three-layer resolution; new `config = NULL` arg | `inverse_categories()`, `sgp-denominators-helpers.R`, `sgp-denominators-s3.R`, `cli`, `stats` | **YES — 3-layer resolution + config arg** |
| `R/sgp-denominators.R` — `convert_rate_stats()` | Stub; always aborts with `rotostats_error_not_implemented` | `cli` | No |
| `R/sgp-denominators-s3.R` — `new_sgp_denominators()` | Constructor for `sgp_denominators` S3 object; sets `attr(., "rate_conversion")` | Base R | No |
| `R/sgp-denominators-s3.R` — S3 methods | `print`, `names`, `length`, `as.double`, `[`, `[[` for `sgp_denominators` | Base R | No |
| `R/sgp-denominators-helpers.R` | `METADATA_COLS`, weight helpers, year-window helpers, `expected_range_normal()` | `stats` | No |
| `R/league-config.R` — `league_config()` | Constructor for `league_config` S3 object; gains `inverse_categories = NULL` param, `validate_inverse_categories()` helper, `$inverse_categories` S3 slot, and `Inverse:` print line | `cli` | **YES — new param + validator + print line** |
| `R/league-config.R` — `validate_inverse_categories()` | New internal helper; validates and uppercases `inverse_categories` arg; aborts with `rotostats_error_invalid_inverse_categories` on non-character or element not in `config$categories` | `cli` | **YES — new function** |
| `R/league-config.R` — `pool_sizes()` | Returns `list(pitchers, hitters)` from config; shared by `sgp()` and `replacement_level()` | `league_config` S3 | No |
| `R/league-history.R` — `league_history()` | Constructor for `league_history` S3 object; validates `team_season` schema | `cli` | No |
| `R/rotostats-package.R` | Package-level Rd stub and `@keywords internal` | — | No |
| `inst/simulations/sim-pvm.R` | Monte Carlo harness for `pvm()`; 4 studies (sum-to-1, pool denominator signal, sub-replacement sensitivity, concentration warning); pre-check gates + full runs; 9,000 total DGP draws | `dgp_pvm.R`, `pvm()`, `stats`, base R | **YES — new file** |
| `inst/simulations/dgp/dgp_pvm.R` | DGP for pvm() MC; generates hitter/pitcher projection frames + replacement objects with correct PLAYER_ID keying; Study 4 uses target_share parameterization for concentration-warning calibration | base R | **YES — new file** |
| `tests/simulations/sim-pvm-results.rds` | Binary MC results (per-replication metrics for all 4 studies) | — | **YES — new file** |
| `tests/simulations/sim-pvm-summary.csv` | Human-readable MC summary; columns: study, scenario_id, n_teams, rate_pool, sub_replacement, cat_pct, metric, value_mean, value_max, value_min, pass | — | **YES — new file** |
| `tests/testthat/test-pvm.R` | TS-PVM-1 through TS-PVM-20 + PROP-1 through PROP-6 + BENCH-1; 130 tests; all PASS | `testthat`, `helper-pvm-fixtures.R` | **YES — new file** |
| `tests/testthat/helper-pvm-fixtures.R` | `make_pvm_replacement()` fixture helper; 5×5 league with 310-player pool; position-keyed by PLAYER_ID | `testthat` | **YES — new file** |
| `inst/simulations/dgp/dgp_c.R` | DGP-C: 393-row pool (258 hitters incl. 3 deterministic cycle players 9901-9903); rejection-sampling guard ensures mono_count >= 12 at all infield positions | — | No |
| `tests/testthat/test-replacement.R` | TS-R6-1/2/3 (cycle fixtures); TS-34 updated; TS-60 to TS-64 (hash invariants + param validation) | `testthat` | No |
| `plans/error-messages.md` | Error/warning class registry; `rotostats_error_invalid_inverse_categories` "Thrown by" column updated to add `league_config()` alongside `sgp_denominators()` | — | No |

---

## ZAA Section

### Purpose

`zaa()` computes per-player, per-category z-scores above the within-position
average for rotisserie baseball projection data. The anchor is the position mean:
a player at the position mean scores `total_zaa = 0`.

`zaa()` is the primary internal building block for `zar()` (z-scores above
replacement). `zar()` reads `attr(zaa_result, "distribution")` to score the
replacement-band stat line without re-running the full z-score loop. See the
ZAR Section.

`zaa()` is a sibling of `par()` in the valuation function family. `par()` computes
points above replacement in SGP units; `zaa()` computes the same concept in z-score
units anchored to the population average rather than the replacement boundary.
`value_plus()` (planned) will consume both as inputs for composite auction valuation.

### Pool-Definition Semantics

Two parameters control how players are grouped for z-score normalization:

**`hitter_pool`** (`"positional"` default or `"combined"`):

- `"positional"`: each hitter position (C, 1B, 2B, SS, 3B, OF, UTIL, etc.)
  forms its own pool. A catcher is compared to other catchers, not to all
  hitters. This matches the FVARz approach.
- `"combined"`: all hitters share one pool (`ALL_HITTERS`). A catcher is
  compared to the full hitter pool. This matches the BIGz/Preseason rank
  approach.

**`pitcher_pool`** (`"combined"` default, `"split"`, or `"none"`):

- `"combined"`: all pitchers in one pool (`ALL_PITCHERS`). Default because SP
  and RP often share categories (W, K) and the combined pool is more stable.
- `"split"`: SP and RP form separate pools. Appropriate when scoring categories
  differ materially between roles (e.g., QS vs SV/HLD).
- `"none"`: identical to `"combined"` in pool formation; retains the
  distinction as a downstream signal for consumers.

When `replacement` is supplied, pool membership is driven by
`attr(replacement, "position_assignments")`. When `replacement = NULL`, pool
membership is derived from the `pos_eligibility` column (first position from the
`/`-separated list), with fallback to a single `"ALL"` pool if the column is
absent.

### `attr(result, "distribution")` Schema

The `distribution` attribute encodes the per-pool per-category normalization
parameters used during z-score computation. `zar()` reads this attribute to
score replacement players without re-running `zaa()`.

**Nested schema** (when `hitter_pool = "positional"` or `pitcher_pool = "split"`):
```r
distribution[["C"]][["HR"]]   # <- list(mean=…, sd=…)
distribution[["SP"]][["ERA"]] # <- list(mean=…, sd=…, sd_vol=…)
```

**Flat schema** (when `hitter_pool = "combined"` or `pitcher_pool != "split"`):
```r
distribution[["HR"]]  # <- list(mean=…, sd=…)
distribution[["ERA"]] # <- list(mean=…, sd=…, sd_vol=…)
```

Each entry is a list with fields:

| Field | Type | Present when | Description |
|---|---|---|---|
| `mean` | numeric | Always | Population mean of the stat within the pool |
| `sd` | numeric | Always | Population SD (denominator n) of the stat within the pool |
| `sd_vol` | numeric | Rate stats only | Population SD of volume-weighted z-scores (`z_raw × IP` or `z_raw × AB`); the re-standardization denominator in Step 2b; absent (not `NA`) for counting stats |

`sd_vol` is absent for counting stats — `zar()` uses its presence to detect rate
stats without re-inspecting `INVERSE_CATEGORIES`.

### Relationship to `par()` and `value_plus()`

| Function | Units | Anchor | Primary Use |
|---|---|---|---|
| `zaa()` | z-scores | Population average | Within-position player ranking; feed to `zar()` |
| `zar()` | z-scores | Replacement line | Replacement-anchored z-scores; feed to `value_plus()` |
| `par()` | SGP | Replacement line | SGP-based PAR; feed to `dollar_values()` |
| `value_plus()` (planned) | composite | Replacement line | Multi-method composite auction valuation |

`zaa()` → `zar()` is the z-score equivalent of `sgp()` → `par()`. The two
pipelines share the same `replacement_level()` output as input but differ in their
scoring unit (z-scores vs SGP).

### Input Contract

| Argument | Type | Required? | Notes |
|---|---|---|---|
| `stats` | data.frame | Conditional | One row per player; must include all `config$categories` columns and `IP`/`AB` when rate stats are scored. Superseded when `replacement` is supplied. |
| `config` | `league_config` | Conditional | From `league_config()`. Superseded when `replacement` is supplied. |
| `replacement` | `replacement_level` output | No | When supplied, restricts pool to rostered players and provides `stats`/`config` via attributes. When `NULL`, all rows in `stats` are used and an inform is emitted. |
| `pitcher_pool` | character(1) | No | `"combined"` (default), `"split"`, or `"none"` |
| `hitter_pool` | character(1) | No | `"positional"` (default) or `"combined"` |
| `category_weight` | named numeric | No | Manual multipliers on `total_zaa` per pool label; overrides `weight_method` |
| `weight_method` | character(1) | No | `"none"` (default), `"linear"`, or `"sqrt"`; auto-scales `total_zaa` by category-count ratio |

### Algorithm Sketch

#### Counting stats (HR, R, RBI, SB, W, K, SV, HLD, QS, SVHD, …)

Within each pool group:
```
z[i, c] = (stat[i, c] − pop_mean(stat[c])) / pop_sd(stat[c])
```
`pop_sd` uses denominator n (not n−1). When `pop_sd = 0` (all identical), `z = 0`.

#### Rate stats (ERA, WHIP, FIP, XFIP, SIERA, XERA, BB/9, HR/9 — all inverse; AVG — standard)

Step 2a: raw z-score (unweighted):
```
z_raw[i, c] = −(stat[i, c] − pop_mean) / pop_sd   # INVERSE_CATEGORIES: negated
z_raw[i, c] =  (stat[i, c] − pop_mean) / pop_sd   # AVG: not negated
```

Step 2b: volume-weight and re-standardize:
```
z_vol[i, c] = z_raw[i, c] × volume[i]             # volume = IP (ERA/WHIP-family) or AB (AVG)
z[i, c]     = z_vol[i, c] / pop_sd(z_vol[c])      # sd_vol_c = pop_sd(z_vol, non-NA)
```
Players with `IP = 0` or `AB = 0` receive `z = NA`; `rotostats_warning_zero_playing_time` fires
once per denominator column per `zaa()` call.

#### `total_zaa` and scaling

```
total_zaa[i] = sum(z[i, c] for all c in config$categories)   # na.rm = FALSE
```

When `weight_method != "none"` or `category_weight` is non-NULL, `total_zaa`
receives a per-pool multiplier. Per-category `zaa_<cat>` columns are never scaled.

`weight_method = "linear"`: multiplier = `n_pos_cats / n_hitter_cats`
`weight_method = "sqrt"`: multiplier = `sqrt(n_pos_cats / n_hitter_cats)`

When `weight_method != "none"` and `pitcher_pool = "combined"` and
`category_weight = NULL`, `rotostats_warning_auto_weight_combined_pool` is emitted
because SP and RP contribute different numbers of non-zero categories but share one
multiplier.

### Output Contract

| Column | Type | Condition | Description |
|---|---|---|---|
| `player_id`, `player_name` | as supplied | When present in working stats | Player identity, first columns |
| `player_type`, `position` | character | Always; `position` only when it can be determined | Side and position the row is valued at |
| `zaa_<CAT>` | numeric | Always | Per-category z-score for each category in `config$categories` order; the category is used exactly as scored (e.g., `` `zaa_BB/9` ``) |
| `total_zaa` | numeric | Always | Sum of the row's own-side z-scores; never `NA` |

Output attributes:

| Attribute | Value | Description |
|---|---|---|
| `attr(result, "units")` | `"zscore"` | Metric type |
| `attr(result, "anchor")` | `"average"` | Anchor relative to population mean |
| `attr(result, "distribution")` | named list | Per-pool per-category normalization parameters; nested or flat depending on `hitter_pool`/`pitcher_pool` |

Row order matches `attr(replacement, "projections")` when `replacement` is supplied;
matches `stats` row order when `replacement = NULL`.

### Error and Warning Classes

| Class | Type | Condition |
|---|---|---|
| `rotostats_error_invalid_parameter` | error | `pitcher_pool`, `hitter_pool`, or `weight_method` is not a valid choice; or `category_weight` is not a named numeric; or required arg (`stats` or `config`) is missing when `replacement = NULL` |
| `rotostats_error_missing_replacement_attrs` | error | `replacement` is non-NULL but `projections` or `config` attribute is absent |
| `rotostats_error_stat_units_mismatch` | error | `attr(replacement, "stat_units")` is not `"raw_projected"` |
| `rotostats_error_not_data_frame` | error | Working stats is not a data frame |
| `rotostats_error_missing_column` | error | A scored category column, `IP`, or `AB` is absent from working stats |
| `rotostats_error_wrong_column_type` | error | A scored category column is present but not numeric |
| `rotostats_warning_zero_playing_time` | warning | Player has `0` or `NA` projected `IP` or `AB`; rate-stat z-score set to `NA` |
| `rotostats_warning_auto_weight_combined_pool` | warning | `weight_method != "none"` AND `pitcher_pool = "combined"` AND `category_weight = NULL` |

### Known Limitations

1. **`na.rm = FALSE` in `total_zaa`**: Players who score a rate stat but have
   zero `IP`/`AB` will have `total_zaa = NA`. This is intentional — NA surfaces
   data quality issues to downstream consumers. Users can handle this with
   `withCallingHandlers(rotostats_warning_zero_playing_time = ...)` and impute
   or filter.

2. **`zar()` implemented**: `zar()` consumes `attr(result, "distribution")` to
   score the replacement-band stat line in z-score units without re-running the
   full pool loop. The `@seealso` tag in `?zaa` now links to `[zar()]`. See the
   ZAR Section below.

3. **`weight_method` with mixed hitter/pitcher categories**: When a combined
   pitcher pool scores different categories than hitters (e.g., no HR for
   pitchers), `n_pos_cats / n_hitter_cats < 1`. The auto-multiplier is designed
   for this but the combined-pool variant (`pitcher_pool = "combined"`) loses
   SP/RP resolution. Use `pitcher_pool = "split"` and `weight_method = "linear"`
   for production valuation.

### Cross-References

| Surface | Location |
|---|---|
| Implementation | `R/zaa.R` |
| Internal helpers | `.pop_sd()` in `R/zaa.R`; `.valuation_output()` in `R/valuation-output.R` |
| `INVERSE_CATEGORIES` constant | `R/inverse-categories.R` |
| Replacement level (produces `replacement` arg) | `R/replacement.R` |
| Error/warning class registry | `plans/error-messages.md` |
| Unit tests | `tests/testthat/test-zaa.R`, `tests/testthat/helper-zaa-fixtures.R` |

---

## ZAR Section

### Purpose

`zar()` computes per-player, per-category z-scores above the replacement level.
It calls `zaa()` internally and subtracts the per-position replacement-band
z-score from each player's `zaa_<cat>` score. A player at exactly the
replacement level for their position has `total_zar` approximately equal to 0
by construction.

`zar()` is the z-score equivalent of `par()` in the valuation function family.
`par()` computes points above replacement in SGP units; `zar()` computes the
same concept in z-score units. Both consume the same `replacement_level()` output
as their first argument. `value_plus()` (planned) will consume `zar()` as one of
its composite inputs.

### Architecture Pattern

`zar()` follows a delegation-heavy pattern:

1. **Own validation** (Steps V1–V3): `include_raw` type check, attribute
   extraction guard (`projections` + `config`), and `multi_pos = "all"` guard.
2. **Delegation to `zaa()`** (Step 1): all parameter validation for
   `pitcher_pool`, `hitter_pool`, `weight_method`, `category_weight`,
   `stat_units`, column presence, and column types is delegated. `zar()` forwards
   these parameters by explicit value; `zaa()`'s `!missing()` guards always apply.
3. **Distribution extraction** (Step 2): reads `attr(zaa_result, "distribution")`
   to score the replacement-band stat line. The replacement player is never passed
   through `zaa()` — the distribution parameters are computed once from rostered
   players and then applied directly to the band-average stat line.
4. **Vectorized subtraction** (Step 4): builds a `(n_players × n_cats)` matrix
   of per-player replacement z-scores via `vapply` over categories (not over
   players), then subtracts in a single matrix operation.

### SP/RP Separate Baseline Rule

SP and RP always use separate replacement stat lines regardless of `pitcher_pool`.
`pitcher_pool` controls the z-score normalization pool in `zaa()` (flat vs.
nested `distribution`). It does NOT affect which `replacement_stats` row is
used as the baseline:

- `pitcher_pool = "combined"`: both SP and RP read from the flat `distribution`
  (same distribution parameters) but from their own row in `replacement_stats`
  (different band-average stat values). An SP replacement player and an RP
  replacement player produce different `total_zar` values from the same
  distribution parameters.
- `pitcher_pool = "split"`: SP and RP each read from their own nested
  `distribution[[pos]]` entry, and from their own `replacement_stats` row.
  Both the normalization and the baseline are position-specific.

### `include_raw` Output Shape Contract

| `include_raw` | Column order |
|---|---|
| `FALSE` (default) | `player_id?`, `zar_<cat1>`, ..., `total_zar` |
| `TRUE` | `player_id?`, `zaa_<cat1>`, ..., `total_zaa`, `zar_<cat1>`, ..., `total_zar` |

`zaa_*` columns always precede `zar_*` columns. Category order within each block
follows `config$categories` order.

### Attribute Contract

| Attribute | Value |
|---|---|
| `attr(result, "units")` | `"zscore"` |
| `attr(result, "anchor")` | `"replacement"` |

### Input Contract

| Argument | Type | Required? | Notes |
|---|---|---|---|
| `replacement` | `replacement_level` output | Yes | Must carry `projections` and `config` attributes; must NOT have `multi_pos = "all"` |
| `include_raw` | logical scalar | No | Default `FALSE`; type-checked only when supplied explicitly |
| `pitcher_pool` | character(1) | No | `"combined"` (default), `"split"`, `"none"`; forwarded to `zaa()` |
| `hitter_pool` | character(1) | No | `"positional"` (default), `"combined"`; forwarded to `zaa()` |
| `category_weight` | named numeric | No | Forwarded to `zaa()` |
| `weight_method` | character(1) | No | `"none"` (default), `"linear"`, `"sqrt"`; forwarded to `zaa()` |

### Algorithm Sketch

For each position `pos` in `replacement_stats$position`:

1. Determine `dist_path`: nested `distribution[[pos]]` when using positional
   hitter pool or split pitcher pool; flat `distribution` otherwise.
2. For each category `c`:
   - **Counting stat**: `repl_z = (repl_stat - dist$mean) / dist$sd`
   - **INVERSE category** (ERA/WHIP-family): `repl_z = -(repl_stat - dist$mean) / dist$sd * repl_IP / dist$sd_vol`
   - **AVG**: `repl_z = (repl_stat - dist$mean) / dist$sd * repl_AB / dist$sd_vol`
   - **Degenerate SD**: `repl_z = 0` when `dist$sd == 0`

Then: `zar[i, c] = zaa[i, c] - repl_z[pos_of_i, c]`

### Error Classes

| Class | Type | Step | Condition |
|---|---|---|---|
| `rotostats_error_invalid_parameter` | error | V1 | `include_raw` not a logical scalar (explicit-path only) |
| `rotostats_error_missing_replacement_attrs` | error | V2 | `projections` or `config` attribute absent from `replacement` |
| `rotostats_error_multi_pos_all_unsupported` | error | V3 | `replacement$params$multi_pos == "all"` |

All remaining validation errors (`pitcher_pool`, `hitter_pool`, etc.) are
delegated to `zaa()` and surface unchanged to the caller.

### Monte Carlo Validation

`zar()` was validated by an 800-replication simulation (`inst/simulation/sim-zar.R`,
4 scenarios × 200 reps) confirming:

| Criterion | Threshold | Observed | Result |
|---|---|---|---|
| Algebraic identity (`zar = zaa - repl_z`) | max error < 1e-10 | 8.88e-16 | PASS |
| Band-mean invariant (replacement player's `zar` = 0) | 0/800 violations | 0/800 | PASS |
| Rank stability (consecutive-rep Spearman rho) | > 0.55 | 0.622 | PASS |
| Call failure rate | < 1% | 0.0% | PASS |
| Regime-break sensitivity (SV hierarchy shift) | directional | S4 > S1 | PASS |

### Cross-References

| Surface | Location |
|---|---|
| Implementation | `R/zar.R` |
| Internal building block | `R/zaa.R` (`zaa()`, `.pop_sd()`) |
| Replacement level (produces `replacement` arg) | `R/replacement.R` |
| `INVERSE_CATEGORIES` constant | `R/inverse-categories.R` |
| Error/warning class registry | `plans/error-messages.md` |
| Monte Carlo harness | `inst/simulation/sim-zar.R` |
| Simulation results | `inst/simulation/sim-zar-results.rds`, `inst/simulation/sim-zar-summary.csv` |
| Unit tests | `tests/testthat/test-zar.R` |

---

## PAR Section

### Purpose

`par()` computes per-player Points Above Replacement (PAR) in SGP units. It is
the direct consumer of `replacement_level()` output: it takes the per-position
replacement stat lines, converts them to SGP via a second `sgp()` call, and
subtracts the resulting position-specific replacement SGP from each player's
individual SGP.

PAR is the primary intermediate metric for rotisserie auction valuation. A player
at exactly the replacement level for their position has `total_par` equal to
approximately 0 by construction. Players above replacement have positive PAR;
players below have negative PAR. Dollar values are derived from PAR by allocating
the league's total surplus budget in proportion to each player's total PAR.

`par()` is a pure anchoring layer: it does not implement any SGP conversion logic.
All rate-stat handling (ERA/WHIP blended-pool formulas, AVG sign flip, IP/AB
weighting) lives inside `sgp()`. The two internal `sgp()` calls use a shared pool
context — the second call operates on a combined frame of player projections plus
replacement rows so that replacement SGP is computed against the same pool
constants as player SGP.

SP and RP always use separate replacement baselines because `replacement_level()`
produces distinct rows for SP and RP in `replacement_stats`. The `par()` function
inherits this separation without any special-casing: position lookup is done via
`match(player_positions, repl_sgp_mat$position)`, and the `position_assignments`
attribute on the `replacement_level()` output maps each player to their role.

### Input Contract

| Argument | Type | Required? | Notes |
|---|---|---|---|
| `replacement` | `replacement_level` output | Yes | Must carry `projections` and `config` attributes; `replacement_from_prices()` output is incompatible (NULL projections) |
| `denominators` | `sgp_denominators` S3 | Yes | Names must match scored categories; carries `attr(., "rate_conversion")` |
| `include_raw` | logical scalar | No | Default `FALSE`; when `TRUE`, prepends `sgp_[CAT]` and `total_sgp` columns |
| `boundary_threshold` | numeric scalar | No | Default `1.0`; band-check trigger (SGP units) |
| `rate_conversion` | character scalar | No | Default `"blended_pool"`; passed through to `sgp()` |
| `pool_baseline` | character scalar | No | Default `"projection_pool"`; passed through to `sgp()` |
| `baseline` | named numeric or NULL | No | Per-category overrides for ERA/WHIP/AVG; unpacked by name and forwarded to `sgp()` |
| `league_history` | `league_history` S3 or NULL | Conditional | Required when `rate_conversion = "blended_pool"` (the default); `sgp()` aborts with `rotostats_error_missing_config_field` when NULL |

### Algorithm Sketch

#### Dual sgp() calls with shared pool context

`par()` calls `sgp()` twice. The first call (Step 4) processes only the player
projection pool and produces `sgp_[CAT]` for every player. The second call
(Step 5) processes a combined frame of player projections plus the replacement
stat rows from `replacement$replacement_stats`. The combined-frame approach
ensures that pool constants (pool_IP, pool_ER, pool_WH, pool_H, pool_AB) are
identical for both players and replacement rows. Replacement rows are identified
by a `.is_replacement` sentinel column added before the `rbind()`; this column is
stripped before the `sgp()` call but retained in the combined frame to extract
replacement row indices after the call.

#### Vectorized PAR subtraction

After extracting replacement SGP per position per category, `par()` uses
`match(player_positions, repl_sgp_mat$position)` (O(n)) to build a position index
for each player, then subtracts in a single vectorized `lapply()` over categories:
`sgp_out[[col]] - repl_sgp_mat[[col]][pos_idx]`. No row-wise loops over players.

#### Band calibration check

After computing `total_par`, `par()` identifies the ±K players around each
position's roster boundary (K = `replacement$params$band_width`) and computes
`stats::median(band_total_par)`. If this median exceeds `boundary_threshold` in
absolute value, `rotostats_warning_band_check` is emitted. The warning direction
("too conservative" / "too aggressive") is derived from the sign of the median.
The check uses `replacement$params$n_teams` and `roster_slots` for boundary
identification; when `n_teams` is miscalibrated, both the PAR anchor and the band
boundary shift identically, so the band check cannot detect miscalibration of
`n_teams` directly — this is a known limitation documented in
`tests/simulations/sim-spec.md §Known Limitations`.

### Output Contract

| Column | Type | Condition | Description |
|---|---|---|---|
| `par_[CAT]` | numeric | Always | SGP above replacement for each scored category; one column per `names(denominators)` |
| `total_par` | numeric | Always | `rowSums(par_[CAT], na.rm = FALSE)` |
| `sgp_[CAT]` | numeric | `include_raw = TRUE` only | Raw SGP per category before replacement subtraction |
| `total_sgp` | numeric | `include_raw = TRUE` only | `rowSums(sgp_[CAT], na.rm = FALSE)` |

Output attributes: `replacement_sgp` (named list, keys = position names, values = named numeric vectors of replacement-level SGP per category), `units = "sgp"`, `anchor = "replacement"`.

Row order matches `attr(replacement, "projections")` exactly.

### Error and Warning Classes

| Class | Type | Step | Condition |
|---|---|---|---|
| `rotostats_error_missing_replacement_attrs` | error | Step 1 | `projections` or `config` attribute absent from `replacement` |
| `rotostats_error_category_mismatch` | error | Step 1b / Step 6 | Scored category in `denominators` absent from `replacement$replacement_stats`, or `sgp_[cat]` column sets mismatch |
| `rotostats_warning_band_check` | warning | Step 11 | Median `total_par` of ±K replacement band exceeds `boundary_threshold` |

`par()` also propagates without modification any warnings from the two internal
`sgp()` calls (`rotostats_warning_missing_category_column`,
`rotostats_warning_zero_playing_time`).

### Known Limitations

1. **Band check cannot detect `n_teams` miscalibration**: When `n_teams` is wrong,
   both the PAR anchor (replacement player total_par ≈ 0 by construction) and the
   band-boundary identification use the same miscalibrated `n_teams`. The median
   band total_par remains near 0 regardless. A reference-configuration parameter
   would be needed for external calibration checking — deferred.

2. **`replacement_from_prices()` output is incompatible**: `par()` requires the
   `projections` and `config` attributes that only `replacement_level()` attaches.
   Users who calibrate replacement level from prices must call `replacement_level()`
   for valuation purposes.

3. **`multi_pos = "all"` rejected**: `par()` aborts with
   `rotostats_error_multi_pos_all_unsupported` when passed a `replacement_level()`
   output produced with `multi_pos = "all"`. Per-position PAR would produce one
   value per eligible position per player, which is incompatible with the one-row-
   per-player contract needed for auction dollar values.

### Cross-References

| Surface | Location |
|---|---|
| Implementation | `R/par.R` |
| SGP conversion (delegated) | `R/sgp.R` |
| Replacement level (produces `replacement` arg) | `R/replacement.R` |
| Error/warning class registry | `plans/error-messages.md` |
| MC simulation harness | `tests/simulations/sim-par.R` |
| Simulation results | `tests/simulations/sim-par-results.rds`, `tests/simulations/sim-par-summary.csv` |
| Unit tests | `tests/testthat/test-par.R`, `tests/testthat/test-par-sim.R` |

---

## Dollar Values Section

### Purpose

`dollar_values()` turns above-replacement valuations into auction prices. It is
the last step of the valuation pipeline and reads only the shared layout
(`?valuation_output`) and `league_config()`; it never sees the projections or
the `replacement_level()` object. `adjust_keeper_inflation()` reprices its
output for the auction that remains once keepers are off the board;
`dollar_values(keepers = )` calls it before reshaping.

### Calculation

```mermaid
%%{init: {'theme': 'neutral'}}%%
graph TD
    V["par() / zar() / pvm() output\none, or a list"] --> CHK["checks\nunits, anchor, columns,\ncategories, same players"]
    CFG["league_config()"] --> CHK
    CHK --> SPLIT{"units?"}
    SPLIT -- "sgp, zscore" --> S1["hitter share =\nconfig$budget_split"]
    SPLIT -- "budget_fraction" --> S2["hitter share =\nsum of batting cat_pct"]
    S1 --> PRICE["per side: $1 per rostered row +\nrest x value / sum(value), value >= 0\nunrostered rows: $0"]
    S2 --> PRICE
    PRICE --> CAT["include_cat: split price by\npositive category value"]
    PRICE --> KEEP["keepers: adjust_keeper_inflation()\nopen price = 1 + (price - 1) x mult\nmult = money above $1 left / excess of open prices"]
    PRICE --> OUT["wide tibble, or long with pivot"]
    CAT --> OUT
    KEEP --> OUT
```

### Invariants

- Prices sum to `n_teams * budget`, and hitters receive exactly their share.
- Rostered rows cost at least $1; rows at or below replacement cost exactly $1.
- Each side is divided on its own. `total_pvm` sums to 1 over all rows,
  unrostered ones included, so dividing across sides would move money between
  them.
- The key is `player_id` plus `player_type`: a two-way player is two rows,
  priced separately.
- `rostered` comes from `replacement_level()`, so the priced pool is the same
  for every method.
- With keepers, open players' adjusted prices plus every keeper salary sum to
  the budget, including salaries of keepers who are not rostered or have no
  row. No open rostered player costs less than $1.

### Cross-References

| Surface | Location |
|---|---|
| Implementation | `R/dollar-values.R`, `R/keeper-inflation.R` |
| Keeper settings | `league_config(keeper = )` in `R/league-config.R` |
| Spec, with the reasoning and known limits | `specs/spec-dollar-values.md` |
| Unit tests | `tests/testthat/test-dollar-values.R`, `tests/testthat/test-keeper-inflation.R`, `tests/testthat/helper-dollar-fixtures.R` |
| Error/warning class registry | `plans/error-messages.md` |

---

## Replacement Level Section

### Purpose

`replacement_level()` computes per-position replacement-level stat lines — the
production of the last freely-available player at each position — and returns
them as the zero-dollar baseline for PAR (Points Above Replacement) in
rotisserie auction valuation.

`replacement_from_prices()` derives the same output schema from historical \$1
auction prices rather than from projections.

### Input Contract

**`replacement_level()` key arguments:**

| Argument | Type | Required? | Notes |
|---|---|---|---|
| `projections` | data.frame | Yes | One row per player; includes `player_id`, `player_name`, `pos_eligibility` (pipe-delimited), `league`, scored categories, `IP`, `AB` |
| `config` | `league_config` | Yes | Provides `n_teams`, `roster_slots`, `pitcher_slots`, `categories` |
| `sort_by` | character | No | `"zscore"` (default) or `"sgp"` |
| `multi_pos` | character | No | `"highest_par"` (default), `"primary"`, `"all"`, `"custom"` |
| `replacement_params` | named list | No | Overrides `default_replacement_params` entries; `cycle_history_window` (integer, [2L, 50L], default 5L) controls rolling hash window depth |
| `max_iter`, `tol` | integer, numeric | No | Convergence controls; defaults `25L`, `0.01` |

### Algorithm Sketch

#### Boundary band with dynamic K cap

The roster boundary at position `pos` is player at rank `b = n_teams x roster_slots[pos]`.
A band of `2K+1` players around `b` is averaged. `K_eff = min(K, floor(b/4))`.
Counting stats = simple mean; ERA/WHIP = IP-weighted mean; AVG = `sum(H)/sum(AB)`.

#### Multi-position iteration loop with state-hash cycle detection

The loop reassigns multi-eligible players to their highest-PAR position each pass.
Convergence requires BOTH zero assignment changes AND `max(|Delta_replacement_stats|) < tol`.

**State-hash cycle detection (this run):**

A rolling ring buffer `assignment_hash_history` of depth `cycle_history_window` (default N=5)
holds the last N canonical assignment hashes. Each pass:

```
hash(a) = paste(names(a)[order(names(a))], a[order(names(a))], collapse = "|")
```

The sort by player ID ensures order-invariance. On any pass where
`new_hash %in% assignment_hash_history`, the loop declares `converged = TRUE` and
breaks. This generalizes the old 2-lag detector to catch cycles of period 2 through N.

**`max_iter` remains the hard upper bound.** Cycles of period > N still hit `max_iter`
and emit `rotostats_warning_convergence_not_reached`. The `rotostats_error_pool_too_small`
abort is unchanged — it is load-bearing for real user input data quality.

### Output Contract

Both functions return a 7-element named list with `replacement_stats`, `positional_adjustments`,
`cliff_metric`, `two_way_players`, `pool_diagnostics`, `method`, and `params`.
Attributes: `stat_units`, `config`, `projections`, `position_assignments`, `converged`,
`iterations`, `delta`.

### Key Invariants (Load-Bearing)

1. **Boundary band**: `K_eff = min(K, floor(b/4))`; verified by Study A and Study D.
2. **Zero-sum**: `abs(sum(roster_slots x scarcity_premium)) < 1e-6`; verified by Study B.
3. **SP/RP separation**: Role inference always runs; verified by TS-17 to TS-21.
4. **State-hash cycle detection**: catches period 2 through N; verified by TS-R6-1/2, Study C `convergence_rate = 1.0`.
5. **`max_iter` hard upper bound**: verified by TS-R6-3.
6. **`rotostats_error_pool_too_small` load-bearing**: abort fires before loop; DGP defects are fixed in DGP, not estimator.

### Name-Match Warning Wiring (replacement-name-match-audit-2026-04-17)

`rotostats_warning_name_match_failure` has two emit sites, both gated by `verbose = TRUE`:

- **Site 1** — `replacement_level()` inside `.validate_league_history_inputs()`: fires when one or more names in `league_history$prices` cannot be cross-matched to `projections` after Unicode NFD normalization and punctuation stripping.
- **Site 2** — `replacement_from_prices()` after column-upcasing: fires when multiple raw spellings in `prices` collapse to the same normalized key (self-deduplication detection; only when `PLAYER_ID` is absent from `prices`).

Both sites use `normalize_player_name()` from `replacement_internal.R`. See `plans/error-messages.md` for the full warning class registry entry.

### Known Limitations and Follow-up Tickets

1. **Study C near-miss resolved**: The 2-lag cycle detection (convergence_rate = 96.6%) has been superseded by the state-hash ring buffer in this run (convergence_rate = 1.0). Higher-order cycles of period 2 through N are now caught.

2. **Study E near-miss (median rank diff = 3, pct_within_2 = 0.46; targets 2.0 and 0.90)**: The remaining gap reflects residual DGP-E sensitivity after the focal-pitcher quality fix; the algorithm correctly uses `n_teams × roster_slots[pos]` for boundary indexing (Study D confirms 100% K_eff correctness). Follow-up: tighten DGP-E focal pitcher or review thresholds (median ≤ 5, pct_within_2 ≥ 0.80 may be more appropriate for a static focal pitcher).

3. **`seed_method = "historical_priors"` deferred**: Validation in place; seeding falls through to primary-position seed. Full historical z-score seeding deferred to a sub-spec.

4. **`boundary_rate_method = "sgp_pool"` deferred**: Validation guard (including `fixed_baseline` incompatibility) is in place; full pool-marginal boundary ranking deferred.

5. **`multi_pos = "all"` designed**: Full design specified in `specs/spec-replacement-multi-pos-all.md`. Output shape: long-form tidy data frame. `par()`, `zar()`, `dollar_values()` reject `"all"` input with `rotostats_error_multi_pos_all_unsupported`. Implementation deferred to a future run.

### Cross-References

| Surface | Location |
|---|---|
| Entry-point functions | `R/replacement.R` |
| All internal helpers | `R/replacement_internal.R` |
| Exported constants | `R/replacement_params.R` |
| `pool_sizes()` | `R/league-config.R:349` |
| Error/warning class registry | `plans/error-messages.md` |
| MC simulation harness | `inst/simulations/replacement-mc.R` |
| DGP helpers | `inst/simulations/dgp/` |
| Algorithm spec | `specs/spec-replacement.md` |

---

## Key Design Decisions (replacement-higher-order-cycle-2026-04-17)

1. **State-hash ring buffer over 2-lag `old_old_assignments`**: The old 2-lag detector caught only period-2 cycles. The new ring buffer of depth N catches any cycle of period 2 through N. With N=5, periods 3, 4, and 5 are also caught. Study C confirmed all observed cycles in DGP-C are period 2 or 3; N=5 provides a 2x safety margin. The detector is O(N x L) per pass — negligible for N <= 50 and typical hash lengths.

2. **Order-invariant hash via `order(names(a))`**: The greedy reassignment loop processes players in arbitrary order that may vary between passes. Sorting by player ID before `paste()` ensures two assignment vectors with identical player-position mappings produce the same hash regardless of evaluation order. Without this sort, genuine cycles would be missed due to hash instability.

3. **`rotostats_error_pool_too_small` abort stays as `cli_abort`**: The Simulator's initial BLOCK proposed relaxing this to a warning for thin DGP-C draws. The Leader rejected this: the error is load-bearing for real user input — every realistic fantasy baseball league has far more eligible players than `n_teams x roster_slots[pos]`. Silently degrading would hide data-quality misconfigurations and corrupt downstream `par()`/`zar()`/`dollar_values()` results. The correct fix was in the DGP (rejection sampling).

4. **DGP-level fix over estimator-behavior change**: When the simulation input (thin DGP-C pool) would never occur in realistic leagues, the correct fix is in the DGP, not in the estimator. The rejection-sampling fix in `dgp_c.R` guarantees mono_count >= 12 at all infield positions, matching the estimator's invariant.

5. **Hash push AFTER cycle check (H3 after H2)**: `new_hash` is pushed onto the ring buffer in H3, after the H2 check. H2 sees only hashes from prior passes. A 2-cycle is detected when pass N+2 returns to the state as pass N — the pass-N hash is in the buffer from two H3 pushes ago. If the push came before the check, false detections would occur when consecutive passes happen to return the same state (which is the primary convergence path H1 handles).

6. **`cycle_history_window` range [2L, 50L], default 5L**: Lower bound 2 is the minimum that can catch a 2-cycle (a window of 1 has semantics equivalent to a 1-lag detector catching fixed points, not cycles). Upper bound 50 prevents accidental memory issues. Default 5 provides margin over observed cycle periods (2 and 3 in DGP-C).

---

## Key Design Decisions (par-2026-04-18)

1. **Dual sgp() calls with shared pool context**: `par()` calls `sgp()` twice — once on the full player pool and once on a combined frame (players + replacement rows). The combined-frame approach ensures that pool constants (pool_IP, pool_ER, pool_WH, pool_H, pool_AB) used for rate-stat SGP are identical for both players and replacement rows. Using separate `sgp()` calls with separate pools would cause systematic bias in rate-stat PAR because the reference pool would differ. The combined frame is assembled by `rbind()` with aligned columns; extra metadata columns in `replacement_stats` (e.g., `position`, `n_band_players`, `cliff_detected`) are dropped before `rbind()` and re-attached after.

2. **`projections$PLAYER_ID` (uppercase) for position lookup**: `replacement_level()` normalizes all column names to uppercase (Step 27). The stored `attr(result, "projections")` therefore has `PLAYER_ID`, not `player_id`. The position lookup in Step 8 uses `position_assignments[projections$PLAYER_ID]` explicitly. Using lowercase silently returns NULL (R's `$` on a missing column returns NULL, not an error), causing `par_cols` to be zero-length and `as.data.frame()` to fail with a row-names length mismatch. This was one of the three bugs found and fixed by the simulator respawn.

3. **`lapply()` instead of `vapply()` for band collection**: The band collection function in Step 11 returns a variable-length vector for each position (size = `band_hi - band_lo + 1`, which varies across positions). `vapply` with `FUN.VALUE = numeric(0L)` requires every call to return exactly length 0, causing a runtime error when bands are non-empty. `lapply()` followed by `unlist()` handles variable-length outputs correctly. This was the second bug fixed by the simulator respawn.

4. **`na.rm = TRUE` in `total_par = rowSums(...)`**: In a mixed hitter/pitcher pool, hitters have NA for pitcher categories (K, SV) and pitchers have NA for hitter categories (HR, R, SB). With `na.rm = FALSE`, every player in a mixed pool gets `total_par = NA`. The correct semantics: a hitter's contribution to pitcher categories is 0, not undefined. Note: this deviates from spec.md §5 which originally specified `na.rm = FALSE` — the spec was superseded by the simulator's finding that `na.rm = FALSE` produces all-NA output in production usage. The spec's `na.rm = FALSE` rationale ("NA propagation to surface data quality issues") applies to `sgp()` output (where NAs indicate genuinely missing data) but not to cross-category PAR summation (where NAs indicate expected absence of category relevance for that player type).

5. **Step 1b category mismatch check before combined-frame rbind**: Without Step 1b, a scored category absent from `replacement$replacement_stats` would be silently added back as NA by the column-alignment loop in Step 5c. The subsequent `setequal()` check in Step 6 would then pass (both player and replacement SGP frames would have the same `sgp_[CAT]` columns, all NA for the missing category). Adding Step 1b ensures that a mismatch is caught early with a clear error message naming the missing categories, before the NA-fill loop masks the problem. This was added in the builder respawn (commit `718da01`) following the tester's BLOCK on AC-9.

6. **SS/2B wider boundary tolerance in simulation**: The Monte Carlo simulation uses `positional_adjustment_method = "fvarz"` (the `replacement_level()` default). `fvarz` applies a scarcity premium to SS (and 2B, to a lesser extent) that shifts their effective replacement baseline above the raw head_count boundary. This is genuine production behavior — it reflects real positional scarcity. The simulation acceptance criterion AC-SIM-2 was revised to apply a 0.10 tolerance for SS and 2B versus 0.05 for other positions. Using `positional_adjustment_method = "none"` in the harness would validate a non-production code path and was rejected.

---

## Key Design Decisions (replacement-multi-pos-all-spec-2026-04-18)

1. **Long-form tidy data frame for `multi_pos = "all"`**: Ineligible `(player, position)` pairs produce no row; memory is proportional to eligible pairs. A 3D array was rejected due to sparse ineligibility structure.

2. **Fractional allocation for zero-sum invariant**: Each multi-eligible player contributes `1/n_eligible` to each position's effective slot count. Tolerance loosened from `1e-6` to `1e-5` for floating-point accumulation in fractional arithmetic.

3. **Downstream reject-not-aggregate**: `par()`, `zar()`, `dollar_values()` reject `"all"` replacement objects with `rotostats_error_multi_pos_all_unsupported`.

4. **`multi_pos` recorded in `params` for all modes**: All `multi_pos` values must be recorded in the `params` element so downstream guards can check mode without inspecting data frame column structure.

---

## Key Design Decisions (replacement-2026-04-16)

1. **Swingman flag before role classification**: `swingman_flag` from raw IP (80-120) computed before role assignment — critical because role classification and band membership are circular.

2. **NaN guard in `compute_positional_adjustments()`**: All four premium methods filter to `valid_cats` before computing differences to prevent `NaN` from bypassing the zero-sum assertion.

3. **2-cycle detection via `old_old_assignments`** (superseded): The 2-lag detector raised Study C convergence_rate from 0.002 to 0.966; the state-hash ring buffer in the replacement-higher-order-cycle-2026-04-17 run raises it from 0.966 to 1.0.

4. **`projections` attribute stripped before iteration loop**: `stored_projections <- projections` saved before the `repeat {}` block prevents copying the large projections data frame on every pass.

---

## Key Design Decisions (sgp-2026-04-16 and sgp-denom-inverse-categories-param-2026-04-17)

1. **Blended-pool fixed-constant approximation**: Pool constants computed once from projected top-N players. Approximation error bounded at 5-15% per player; cancels in aggregate standings comparisons.

2. **`attr(denominators, "rate_conversion")` on outer S3 object**: Compatibility check reads from outer `sgp_denominators` object, not `$denominators`. Reading the wrong level silently returns `NULL`, which would always pass the check spuriously.

3. **Warning class split — `rotostats_warning_missing_category_column` vs `rotostats_warning_zero_playing_time`**: Two distinct warning classes replace the former dual-use design. Callers may suppress either class independently via `withCallingHandlers`.

4. **SVHD auto-derivation with `.frequency_id`**: The correct call uses `.frequency_id = "sgp_svhd_derivation"`. Omitting this caused a runtime crash (BLOCK-1 in tester round 1, fixed in builder round 2).

5. **`total_sgp` uses `na.rm = FALSE`**: Any per-category NA propagates to `total_sgp` to surface data quality issues downstream.

6. **`INVERSE_CATEGORIES` constant replaced by `inverse_categories` argument**: The `missing()` primitive distinguishes the default-path behavior (silent intersection) from the explicit-path behavior (strict validation). **Note:** This is superseded by the inverse-categories-2026-04-21 run — see below.

7. **BABIP added to `RATE_STAT_DENOMINATORS`**: BABIP is AB-denominated (like SLG). Adding it to the built-in lookup means users can include BABIP as a scored category without supplying `rate_denominators`.

---

## Key Design Decisions (inverse-categories-2026-04-21)

1. **Option (a) for Layer-2 — new `config = NULL` arg on `sgp_denominators()`**: Three candidate approaches for Layer-2 config inheritance were evaluated: (a) new `config` arg on `sgp_denominators()`, (b) attach a `config` slot to `league_history`, (c) punt Layer-2 to future work. Option (a) was chosen because it is minimal, explicit, and matches the existing pattern (`convert_rate_stats()` already accepts `league_config = NULL`). Option (b) was rejected: `league_history`'s own header comment reads "Holds only historical data. Structural league settings live in league_config()" — adding config to a data-holding object violates its design intent. Option (c) was rejected: it would violate plan acceptance criterion §5.

2. **Full-replacement override semantics (Layer-1 wins unconditionally)**: When the user passes both `inverse_categories = "FIP"` and `config = some_config`, Layer-1 wins and config is never consulted. No merging or augmentation occurs. This matches the existing `sgp_denominators()` philosophy: explicit beats implicit, and silent merging would be a source of hard-to-debug surprises when users want to test a specific configuration.

3. **All-uppercase `INVERSE_CATEGORIES` (post-review fix)**: The constant is stored as `"XFIP"` and `"XERA"` (all-uppercase) to match the package-wide normalization convention. `validate_categories()` uppercases `config$categories`, `sgp_denominators()` uppercases `team_season` column names, and Layer-1 `inverse_categories` input is uppercased before validation. Storing the constant in mixed-case would have broken Layer-3 `intersect(scoring_categories, inverse_categories())` because the LHS is already uppercase — mixed-case entries in the RHS would never match scored columns. Users who type `"xFIP"` have it uppercased at config/arg validation time, so the mixed-case form is never observed by downstream consumers.

4. **`!is.null()` detection instead of `missing()` for Layer-1**: The old `inverse_categories_is_default <- missing(inverse_categories)` flag (line 308 of the original source) was eliminated. With the new default of `NULL`, Layer-1 detection uses `!is.null(inverse_categories)` directly. Both approaches are equivalent when the default is NULL; the `!is.null()` form is simpler, avoids the `missing()` primitive (which has subtle semantics in do.call contexts), and removes one variable from the resolution block.

5. **Layer-3 as `intersect(scoring_categories, inverse_categories())`**: Rather than returning the full `INVERSE_CATEGORIES` vector, Layer-3 intersects with the actually-scored categories. This ensures that a batting-only league never gets ERA/WHIP direction-flips, and a league scoring FIP automatically gets FIP direction-flips. The intersection is the same formula that was implicit in the old hardcoded default (which was equivalent to `intersect(scoring_categories, c("ERA","WHIP"))` when those were the only inverse categories). Extending the lookup to 8 entries preserves the old ERA/WHIP behavior while enabling FIP/XFIP/SIERA/XERA/BB9/HR9 leagues to get correct directionality without user action.

6. **Minimum-viable config consultation surface**: Only `config$inverse_categories` is read in `sgp_denominators()`. No other config fields (`config$categories`, `config$n_teams`, etc.) are consulted in this run. This was a deliberate "minimal surface" decision: additive for Plan B and future consumers without introducing hidden cross-field coupling now.

---

## Key Design Decisions (zaa-2026-04-21)

1. **Population SD with denominator n (not n−1)**: `zaa()` uses `.pop_sd(x) = sqrt(mean((x - mean(x))^2))` throughout — both for counting-stat z-scores and for the rate-stat re-standardization denominator (`sd_vol_c`). This matches the spec and ensures that `zar()` can reproduce exact z-scores from the stored `distribution` attribute without requiring access to the original player pool. Sample SD (n−1) would produce different values depending on pool size and would not reconstruct correctly in `zar()`.

2. **Volume-weighting then re-standardization for rate stats**: A two-step approach rather than simple z-score of the rate stat:
   - Step 2a: raw z-score from the unweighted rate stat (e.g., ERA z-score ignoring IP).
   - Step 2b: multiply by volume (IP or AB), then re-standardize by `pop_sd(z_vol)`.
   This credits high-IP pitchers more than low-IP pitchers for identical ERA performance, matching how ERA affects fantasy standings (total ER allowed, not ERA per se). The `sd_vol` stored in `distribution` allows `zar()` to apply the same denominator to replacement-level rate stats.

3. **`as.character(position_assignments)` strips names — fix via `stats::setNames`**: The tester's BLOCK uncovered that `as.character()` on a named character vector returns an unnamed vector. Subsequent named indexing (`pa_pools[player_id]`) returns NA for all entries. The fix (`stats::setNames(as.character(x), names(x))`) preserves the name-value structure. This was also the root cause of the `blank_labels` NA crash (Bug 1 → Bug 2), resolved by guarding `blank_labels <- is.na(pool_labels) | pool_labels == ""`.

4. **`weight_method` scales only `total_zaa`, never per-category columns**: Applying the category-count multiplier to `zaa_<cat>` columns would corrupt the `distribution` attribute's usefulness (the per-category values would no longer match the normalized z-scores). Only `total_zaa` is a composite quantity that warrants scaling for cross-position comparability. This matches the sgp-rate-formulas convention where per-category SGP columns are pre-scaling values.

5. **`@seealso` excludes `zar()` until implemented**: The builder's original `@seealso` included `[zar()]`, causing `R CMD check WARNING: Missing link or links in Rd file 'zaa.Rd': 'zar'`. The fix drops the link. The scriber will restore it in the `zar` implementation run. This is the correct tradeoff: a WARNING in check is a CI failure; a missing cross-reference in docs is a minor UX issue that is resolved with the next function's implementation.

6. **`@importFrom stats setNames` added per-file**: The package convention (from `par.R`, `replacement.R`) is to declare `@importFrom` tags inline at the using function's roxygen block, not at the package level. `cli`, `rlang`, and `checkmate` are in `DESCRIPTION Imports` and do not require `@importFrom`. `stats` is not in `Imports`; only `stats::setNames` is used in `zaa.R`, so `@importFrom stats setNames` was added to `zaa()`'s roxygen header.
