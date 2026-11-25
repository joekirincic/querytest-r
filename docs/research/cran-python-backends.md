# How Python-backed R packages pass `R CMD check --as-cran`

Research for [issue #4](https://github.com/joekirincic/querytest-r/issues/4). Feeds
[#10](https://github.com/joekirincic/querytest-r/issues/10) (`install_querytest()` design) and
[#11](https://github.com/joekirincic/querytest-r/issues/11) (reconciling `git+https` with CRAN policy).
Sections 1.2, 1.3 and 5 are also direct input to
[#13](https://github.com/joekirincic/querytest-r/issues/13) (testing strategy),
[#18](https://github.com/joekirincic/querytest-r/issues/18) (precomputed vignettes) and
[#20](https://github.com/joekirincic/querytest-r/issues/20) (`--as-cran` to 0/0/0).
**This document gathers evidence. It does not decide anything.**

(Note: issue #4's body refers to "ticket 9" and "ticket 10"; the tickets it means are #10 and #11 as
numbered above.)

Evidence gathered 2026-07-25. Primary sources only: CRAN Repository Policy, Writing R Extensions,
R Internals, and the actual `DESCRIPTION` / `.Rbuildignore` / `R/` / `tests/` / `vignettes/` files of
real CRAN packages, plus the live CRAN check-result pages. GitHub sources were read at branch tip on
that date; CRAN sources were read from the `cran/` read-only mirror, which tracks released CRAN
tarballs.

Every claim is tagged **[VERIFIED]** (I read the primary text or file myself) or **[INFERRED]**
(reasoning on top of verified facts). A short **Gaps** section lists what I could not confirm.

---

## Q1. The offline constraint: how do these packages keep Python off the check machine?

### 1.0 First, a correction to the framing

The ticket and the map both assume "CRAN's check machines have no network." **I could not find a
primary source that says this.** [GAP — see Gaps section.] What the primary sources actually say is
weaker and more useful:

> "Packages which use Internet resources should fail gracefully with an informative message if the
> resource is not available or has changed (and not give a check warning nor error)."
> — [CRAN Repository Policy](https://cran.r-project.org/web/packages/policies.html) **[VERIFIED]**

and, from the other direction:

> "a set of these customizations similar to those used by CRAN can be selected by the option
> `--as-cran` (**which works best if Internet access is available**)."
> — [Writing R Extensions §1.3.1](https://cran.r-project.org/doc/manuals/r-release/R-exts.html) **[VERIFIED]**

So the operative constraint is not "the network is physically absent" but "**your package must not
require the network to check cleanly, on any machine, ever**" — because CRAN runs 13 flavors on
heterogeneous hardware and a network-dependent check is a check that will eventually be red. For
practical purposes this is the same constraint, but it matters for how you write the guard: the
correct pattern is *skip / don't-run*, not *retry*.

Note also **[VERIFIED]** that CRAN's incoming checks run with
`_R_CHECK_SUGGESTS_ONLY_=true` and various `_R_CHECK_DEPENDS_ONLY_*` variables
([R Internals, "Tools"](https://cran.r-project.org/doc/manuals/r-release/R-ints.html)): examples,
tests and vignettes run in a temporary library containing *only* declared dependencies. Anything not
in `Depends`/`Imports`/`Suggests` is unavailable regardless of network.

### 1.1 Examples: `\dontrun{}` vs `\donttest{}` — these are NOT interchangeable

This is the single most commonly-got-wrong mechanic, so quoting both in full.

`\dontrun{}` **[VERIFIED]**, Writing R Extensions §2.1.1:

> "You can use `\dontrun{}` for text that should only be shown, but not run ... Thus, example code
> not included in `\dontrun` must be executable! In addition, it should not use any system-specific
> features or require special facilities (such as **Internet access** or write permission to specific
> directories). Text included in `\dontrun` is indicated by comments in the processed help files: it
> need not be valid R code..."

`\donttest{}` **[VERIFIED]**, same section:

> "Finally, there is `\donttest`, used (at the beginning of a separate line) to mark code that should
> be run by `example()` but not by `R CMD check` (**by default**: the option `--run-donttest` can be
> used). ... Note that code included in `\donttest` must be correct R code, and any packages used
> should be declared in the `DESCRIPTION` file."

And the part that catches people **[VERIFIED]**, [R Internals, `_R_CHECK_DONTTEST_EXAMPLES_`](https://cran.r-project.org/doc/manuals/r-release/R-ints.html):

> "`_R_CHECK_DONTTEST_EXAMPLES_` — If true and examples are found with `\donttest` sections, the
> tests are run in one pass with these commented out and then in a second pass including the
> `\donttest` sections ... **Default: false unless `--as-cran` is specified** (which can be
> overridden by setting `_R_CHECK_DONTTEST_EXAMPLES_=false`)."

**Consequence, and it is decisive for this project: under `R CMD check --as-cran`, `\donttest{}`
examples ARE executed.** `\donttest` protects you from a plain `R CMD check`; it does not protect you
from the check the map's destination requires. Only `\dontrun{}` guarantees the code is never run.

Corroborating prior art **[VERIFIED]**: every Python-installing entry point I read is documented with
`\dontrun{}`, never `\donttest{}` —
[`spacyr::spacy_install`](https://github.com/quanteda/spacyr/blob/master/R/spacy_install.R#L31-L32),
[`theft::install_python_pkgs`](https://github.com/cran/theft/blob/master/man/install_python_pkgs.Rd),
`theft::install_kats`, `theft::install_pyhctsa`.

### 1.2 Tests: `skip_on_cran()` and its two mechanisms

`testthat::skip_on_cran()` is a thin wrapper around an environment-variable check
([r-lib/testthat `R/skip.R`](https://github.com/r-lib/testthat/blob/main/R/skip.R)) **[VERIFIED]**:

```r
skip_on_cran <- function() {
  skip_if(on_cran(), "On CRAN")
}

on_cran <- function() {
  env <- Sys.getenv("NOT_CRAN")
  if (identical(env, "")) {
    !interactive()          # unset => assume CRAN in any non-interactive session
  } else {
    !isTRUE(as.logical(env))
  }
}
```

Two things follow. **[VERIFIED]** (a) `NOT_CRAN` unset + non-interactive ⇒ skipped, so a bare
`R CMD check` from a terminal skips them. (b) `devtools::check()` sets `NOT_CRAN=true`, so your local
`devtools::check()` **runs** what CRAN skips — a persistent source of "passes locally, red on CRAN"
and, more relevant here, of "passes on CRAN, fails locally because Python isn't there."

Two distinct patterns in the wild:

**Pattern A — belt-and-braces per-test, used by spacyr and theft** **[VERIFIED]**. Every
Python-touching test opens with `skip_on_cran()` plus OS skips, and a local helper that skips if the
Python side can't initialise
([`spacyr` tests/testthat/utils.R](https://github.com/quanteda/spacyr/blob/master/tests/testthat/utils.R)):

```r
try_spacy_initialize <- function() {
  if (methods::is(try(spacy_initialize()), "try-error"))
    testthat::skip("Can't initialize")
}
```

**Pattern B — gate the whole suite, used by reticulate** **[VERIFIED]**. reticulate's
`tests/testthat.R` refuses to run the suite at all unless an env var is set
([reticulate tests/testthat.R](https://github.com/rstudio/reticulate/blob/main/tests/testthat.R)):

```r
on_cran <- !isTRUE(as.logical(Sys.getenv("NOT_CRAN", "false")))
if (on_cran) {
  message("env var 'NOT_CRAN=true' not defined; Skipping tests on CRAN")
  return()
}
```

and on top of that reticulate **shadows `test_that()` inside its own namespace**
([reticulate R/testthat-helpers.R](https://github.com/rstudio/reticulate/blob/main/R/testthat-helpers.R))
so that *no* test can accidentally need Python **[VERIFIED]**:

```r
test_that <- function(desc, code) {
  enabled <- Sys.getenv("RETICULATE_TESTS_ENABLED", unset = "FALSE")
  if (enabled %in% "FALSE") testthat::skip_on_cran()
  skip_if_no_python()
  # ... delegate to testthat::test_that
}
```

`skip_if_no_python()` is **reticulate-internal, not exported** **[VERIFIED]** — I checked
`R/testthat-helpers.R`; these helpers (`skip_if_no_python`, `skip_if_no_numpy`,
`skip_if_module_not_available`, …) are private to reticulate. A downstream package must write its own.
The canonical body is trivially reproducible:

```r
skip_if_no_python <- function() {
  if (identical(getOption("reticulate.python.disabled"), TRUE))
    skip("Python bindings not available for testing")
  if (!py_available(initialize = TRUE))
    skip("Python bindings not available for testing")
}
```

tensorflow uses the same idea at module granularity
([tensorflow tests/testthat/helper-utils.R](https://github.com/rstudio/tensorflow/blob/main/tests/testthat/helper-utils.R)) **[VERIFIED]**:

```r
skip_if_no_tensorflow <- function() {
  if (!reticulate::py_module_available("tensorflow"))
    skip("TensorFlow not available for testing")
}
```

**[INFERRED]** The robust composite is `skip_on_cran()` *and* a capability skip. `skip_on_cran()`
alone leaves you red on any CI or user machine without Python; the capability skip alone leaves you
executing Python on CRAN whenever a check machine happens to have a usable interpreter, which is
non-deterministic across 13 flavors.

### 1.3 Vignettes: three real strategies, in ascending order of machinery

`R CMD build` re-runs vignettes to produce `inst/doc`, and `R CMD check` re-builds them again
("checking re-building of vignette outputs"). So a vignette that needs Python needs Python at build
*and* check time. Three ways out, all attested:

**(a) Don't write executable chunks at all — reticulate's own choice.** **[VERIFIED]** I counted
executable chunks in reticulate's shipped vignettes:

| vignette | `` ```{r} `` chunks | plain `` ```r `` fences |
| --- | --- | --- |
| `calling_python.Rmd` | 0 | 27 |
| `arrays.Rmd` | 0 | 24 |
| `python_dependencies.Rmd` | 0 | 0 |
| `package.Rmd` | 0 | 0 |

reticulate — *the* reticulate — ships zero evaluated code in its vignettes. Code is shown in
non-executable ```` ```r ```` fences with the output hand-pasted into a following fence. Nothing
runs; nothing can fail. `VignetteBuilder: knitr` is still declared, and `knitr`/`rmarkdown` are still
in `Suggests`, because the engine still has to render the markdown.

**(b) Per-chunk `eval = FALSE` — theft's choice.** **[VERIFIED]**
[`theft/vignettes/theft.Rmd`](https://github.com/cran/theft/blob/master/vignettes/theft.Rmd) is a
normal knitr vignette; the chunks that would touch Python carry `eval = FALSE`, while the pure-R
chunks evaluate normally. Cheapest option when only part of the story is Python-backed.

**(c) Precompute: the `.Rmd.orig` convention.** **[VERIFIED]** This is not an R-core feature — it is a
community convention with no mention in Writing R Extensions — but it is thoroughly established:
a GitHub code search over the `cran/` mirror returns **391 matches for `Rmd.orig`** across CRAN
packages, plus a long tail of `precompile.R` / `precompute.R` / `build_vignettes.R` scripts
(`tidygeocoder`, `nasapower`, `weatherOz`, `rgugik`, `f1dataR`, `PROJ`, `APCalign`, `shoredate`, …).
The mechanics: keep the real source as `vignettes/foo.Rmd.orig`, run `knitr::knit()` on it *by hand*
on a machine that has Python, commit the resulting `vignettes/foo.Rmd` (which contains only static
output), and `.Rbuildignore` the `.orig` file and the precompile script. The shipped `.Rmd` still
declares a vignette engine but has nothing left to execute.

**keras3 does exactly this at a larger scale** **[VERIFIED]**: it keeps a whole Rbuildignored
`vignettes-src/` tree (`^vignettes-src$` in
[`.Rbuildignore`](https://github.com/rstudio/keras3/blob/main/.Rbuildignore)), renders it via
`tools/knit.R` (also Rbuildignored), and ships `vignettes/*.Rmd` containing **zero executable
chunks** plus committed PNG figure directories (`vignettes/getting_started/unnamed-chunk-9-1.png`
etc.). The source vignette has `knit: ({source(here::here("tools/knit.R")); knit_vignette})` in its
YAML; the shipped one does not.

**(d) Static vignettes via `R.rsp::asis` — spacyr's choice.** **[VERIFIED]** spacyr's
`DESCRIPTION` says `VignetteBuilder: R.rsp` and its `vignettes/` contains a pre-rendered
`using_spacyr.html` next to a six-line
[`using_spacyr.html.asis`](https://github.com/quanteda/spacyr/blob/master/vignettes/using_spacyr.html.asis):

```
%\VignetteIndexEntry{A Guide to Using spacyr}
%\VignetteEngine{R.rsp::asis}
%\VignetteKeyword{PDF}
%\VignetteKeyword{HTML}
...
```

The `.asis` engine ships the adjacent file verbatim as the vignette. Nothing is rendered at build or
check time at all — the strongest possible guarantee. Cost: `R.rsp` in `Suggests` + `VignetteBuilder`,
and the vignette is a build artifact you must remember to regenerate.

`R CMD build --no-build-vignettes` / `BuildVignettes: no` exists **[VERIFIED]**, but Writing R
Extensions says it "should only be used exceptionally, for example if the PDFs include large figures
which are not part of the package sources (and hence only in packages which do not have an Open
Source license)" — i.e. not applicable here.

---

## Q2. VCS runtime dependencies: what policy says, and who actually does it

### 2.1 What CRAN Repository Policy actually says — verbatim

All quotes **[VERIFIED]** from <https://cran.r-project.org/web/packages/policies.html>, read
2026-07-25.

On downloading software as part of installation:

> "(Using external C/C++/Fortran/other libraries.) Where a package wishes to make use of a library not
> written solely for the package, the package installation should first look to see if it is already
> installed and if so is of a suitable version. In case not, it is desirable to include the library
> sources in the package and compile them as part of package installation. **If the sources are too
> large, it is acceptable to download them as part of installation, but do ensure that the download is
> of a fixed version rather than the latest.** Only as a last resort and with the agreement of the CRAN
> team should a package download pre-compiled software."

On secure downloads:

> "Downloads of additional software or data as part of package installation or startup should only use
> _secure_ download mechanisms (e.g., 'https'). For downloads of more than a few MB, ensure that a
> sufficiently large timeout is set."

On licensing of downloaded components:

> "('All components' includes any downloaded at installation or during use.)"

On failing gracefully:

> "Packages which use Internet resources should fail gracefully with an informative message if the
> resource is not available or has changed (and not give a check warning nor error)."

On external resource etiquette:

> "Use of external resources such as websites must be kept to a minimum. In particular, 'rate limit'
> errors for websites (such as HTTP codes 429 and 403) must be avoided (and do bear in mind that other
> packages may be using the same resource)."

**Two observations about what is NOT in the policy** **[VERIFIED]**:

1. The word `SystemRequirements` **does not appear anywhere in CRAN Repository Policy.** I grepped the
   full policy text. There is no policy-level rule about it at all.
2. There is **no prohibition on a package downloading and installing software at *runtime*, on the
   user's explicit request.** The quoted paragraph governs *package installation* (i.e. what happens
   during `R CMD INSTALL`), and it is written about C/C++/Fortran libraries. An exported
   `install_foo()` that the user calls deliberately in their own session sits outside that paragraph
   entirely. The constraints that *do* bind it are the filesystem rule (§Q5 below), the https rule,
   and the "fail gracefully" rule.

The "fixed version rather than the latest" phrase is the closest thing to a directly applicable rule
for a `git+https` install, and it argues for **pinning a ref**, which the map already specifies.

### 2.2 Is there ANY CRAN package that installs a Python dependency from a VCS/git URL at runtime?

**Yes. Several. This is the strongest single finding in this document.** **[VERIFIED]**

Method: GitHub code search over the `cran/` read-only CRAN mirror for the literal string
`git+https` restricted to R sources (`org:cran language:R`), then cross-referenced against
`tools::CRAN_package_db()` (24,422 packages, fetched 2026-07-25) to confirm each is *currently
published*, not archived, and against each package's live CRAN check-results page.

| Package | Current CRAN version / date | What it does | CRAN check status (all 13 flavors, 2026-07-25) |
| --- | --- | --- | --- |
| **theft** | 0.8.4, 2026-04-29 | `reticulate::virtualenv_install(venv, "git+https://github.com/hendersontrent/theft-kats.git")` and `".../pyhctsa.git"` — **Python packages that are not on PyPI** | **OK** on all |
| **pharmr** | 2.1.1, 2026-05-28 | `reticulate::py_install(paste0('git+https://github.com/pharmpy/pharmpy.git@', PHARMPY_COMMIT))` — **pinned to a 40-char commit SHA** | **OK** on all |
| **laminr** | 1.3.1, 2026-07-07 | `require_module(..., source = "git+https://github.com/laminlabs/lamindb.git#subdirectory=sub/...")` layered over `reticulate::py_require()` | **OK** on all |
| **mglasso** | 0.1.2, 2022-09-08 | `py_install(..., pip_options = 'git+https://github.com/neurospin/pylearn-parsimony.git')` | live |
| **dgpsi** | 2.6.0, 2025-10-15 | `conda_install(..., packages = "git+https://github.com/mingdeyu/DGP.git", pip = TRUE)` on a dev-version branch | live |
| **fastai** | 2.2.2, 2024-04-11 | git+https extras, currently commented out | live |
| kerastuneR | — | `from_git = TRUE` ⇒ `git+https://github.com/keras-team/keras-tuner.git`; **not in the current CRAN db (archived)** | n/a |

The three most relevant, spelled out:

**theft** is the closest analogue to querytest-r's situation and deserves close reading. It installs
`theft-kats` and `pyhctsa` — Python packages that live only on GitHub — from `git+https` at runtime,
via `reticulate::virtualenv_install()`. Its
[`DESCRIPTION`](https://github.com/cran/theft/blob/master/DESCRIPTION) declares
`Imports: ... reticulate` and **no `SystemRequirements` field at all**. Its
[`R/installs.R`](https://github.com/cran/theft/blob/master/R/installs.R) exports
`install_python_pkgs(venv, python, hctsa = FALSE)`, `install_kats(venv, python)`,
`install_pyhctsa(venv, python)`. Every one is documented with `\dontrun{}`. Its
[tests](https://github.com/cran/theft/blob/master/tests/testthat/test-calculate_features.R) exercise
only the pure-R feature sets, with `skip_on_cran()` on the heavier ones. Its vignette uses
`eval = FALSE` on the Python-touching chunks. Result: `OK` on all 13 CRAN flavors.

**pharmr** is the pinning exemplar. From
[`R/install.R`](https://github.com/cran/pharmr/blob/master/R/install.R):

```r
PHARMPY_COMMIT <- "f3b3a26831873d1dd1f0f3580496c5a849e379bf"
pharmpy_to_install <- paste0('git+https://github.com/pharmpy/pharmpy.git@', PHARMPY_COMMIT)
```

This is literally CRAN's "a fixed version rather than the latest" applied to a git URL. pharmr also
declares `SystemRequirements: Python (>= 3.11.0)` and offers non-devel install paths that use PyPI
(`pharmpy-core`) — the git path is the `version = 'devel'` branch, not the default.

**laminr** shows the `py_require()` route: `reticulate::py_require()` itself accepts a `git+https`
source (reticulate documents this in `man/py_require.Rd` **[VERIFIED]**), so declaring a VCS
dependency does not require an `install_*()` helper at all.

**[INFERRED, high confidence]** A `git+https` runtime install of a Python dependency is not a CRAN
policy violation per se, and demonstrably does not prevent a clean check, provided nothing at check
time attempts to perform it. The mechanism that makes it survivable is entirely on the R side —
`\dontrun{}`, `skip_on_cran()`, non-executing vignettes — and is orthogonal to *where* the Python
package is hosted. **[INFERRED, moderate confidence]** The residual risk is reviewer discretion at
submission, which is not observable from published artifacts; but the existence of *current* packages
published in 2026-04 through 2026-07 doing exactly this means it is not an automatic rejection.

---

## Q3. `SystemRequirements`: conventions and whether 3.14.3 is a problem

### 3.1 What the field is, formally

**[VERIFIED]** Writing R Extensions §1.1.1:

> "Dependencies external to the R system should be listed in the 'SystemRequirements' field, possibly
> amplified in a separate README file."

**[VERIFIED]** And on enforcement, from the Fortran discussion in §1.2.3 (the only place R-exts states
the semantics plainly):

> "It is good practice to describe a Fortran version requirement in `DESCRIPTION`'s
> 'SystemRequirements' field. **Note that this is purely for information**: the package also needs a
> `configure` script to determine the compiler and set appropriate option(s) and test that the
> features needed from the standard are actually supported."

The one exception where the field *is* machine-read is the C++ standard (`SystemRequirements: C++23`
vs `CXX_STD` in `Makevars`, "This is checked by `R CMD check`") **[VERIFIED]**. There is **no
equivalent machinery for Python.** Nothing in `R CMD check` parses `Python (>= x.y.z)`, and — as noted
above — CRAN Repository Policy never mentions the field.

**[INFERRED, high confidence]** Declaring `Python (>= 3.14.3)` therefore cannot by itself cause a
check NOTE/WARNING/ERROR. It is documentation for humans (users, and CRAN reviewers reading your
submission).

### 3.2 What the convention actually looks like on CRAN today

**[VERIFIED]** From `tools::CRAN_package_db()`, 24,422 packages, 2026-07-25:

- **99** packages mention Python in `SystemRequirements`.
- **224** packages have reticulate in `Depends`/`Imports`; another **94** in `Suggests`.
- Of those 224 reticulate-importing packages, only **70** declare Python in `SystemRequirements`
  and only **85** have any `SystemRequirements` at all. **So roughly two-thirds of reticulate-backed
  CRAN packages don't declare a Python requirement at all** — including keras3, spacyr, and theft.

Dominant format, by frequency of the whole field value:

```
7   Python (>= 3.6.0)
3   Python (>= 2.7.0)
2   Python (>= 3.6)     2   Python (>= 3.7)
2   Python (>= 3.8.0)   2   Python (>= 3.8)
1   Python (>= 3.11.0)
1   Python (>= 3.12), animl-py
1   Python (>= 3.9), docling (>= 2.20.0; tested with 2.107.0)
```

The convention is unambiguous: **`Python (>= X.Y.Z)`**, R-style version syntax, optionally followed by
a comma-separated list of required Python packages. reticulate itself uses
`SystemRequirements: Python (>= 2.7.0)`; tensorflow uses `SystemRequirements: TensorFlow (https://www.tensorflow.org/)`
(no Python version at all); keras3 and spacyr have no field. **[VERIFIED]**

### 3.3 Is 3.14.3 a problem?

**[VERIFIED]** Two independent facts:

1. **Python 3.14.3 was released 2026-02-03**, and the 3.14 series (3.14.0, 2025-10-07) is the current
   stable series; the latest patch as of today is **3.14.6 (2026-06-10)**
   (<https://www.python.org/downloads/>). So 3.14.3 is ~6 months old and 3.14 is ~9 months old. It is
   not bleeding-edge in absolute terms.
2. **It would nonetheless be the highest Python floor on CRAN by a wide margin.** The complete list of
   CRAN packages declaring a floor of 3.11 or above is *five*:

   | Package | `SystemRequirements` |
   | --- | --- |
   | animl 3.3.1 | `Python (>= 3.12), animl-py` |
   | pharmr 2.1.1 | `Python (>= 3.11.0)` |
   | HOIF 0.2.0 | `Python (>= 3.11) with the 'u-stats', 'numpy' and 'torch' packages...` |
   | ustats 0.1.5 | `Python (>= 3.11); Python packages: u-stats, numpy, torch...` |
   | VertexWiseR 1.5.2 | `... Python (<= v3.12) ...` (an upper bound) |

   The maximum floor anywhere on CRAN is **3.12**. Nothing declares 3.13 or 3.14.

**[INFERRED, high confidence]** The declaration itself is harmless. The real cost of a 3.14.3 floor is
borne by *users*, not by the checker: on a machine whose system Python is 3.11 or 3.12 (still common),
the package cannot work until a 3.14 interpreter is acquired. `reticulate::install_python()`'s own
default is still `"3.12:latest"` **[VERIFIED]** — a signal of where the ecosystem's centre of mass
sits. Acquiring 3.14.3 means pyenv building from source on macOS/Linux (minutes, plus system build
deps) or, via `py_require()`, uv fetching a python-build-standalone binary.

**[GAP]** I did not verify that pyenv and uv currently offer 3.14.3 builds for macOS-arm64, Windows and
Linux. That is a concrete, cheap thing to test and is arguably a prototype ticket rather than a
research question. It also connects to the map's existing open item "Windows and macOS-ARM specifics
for acquiring Python 3.14.3."

**[GAP]** I could not determine which Python versions are installed on CRAN's check flavors. It
almost certainly does not matter if the package never touches Python at check time — but if any
Python-touching code is left un-skipped, this becomes an unknowable, per-flavor lottery.

---

## Q4. Prior art: what the four reference packages actually do

All read at branch tip, 2026-07-25.

| | **reticulate** | **tensorflow** | **keras3** | **spacyr** | **theft** |
| --- | --- | --- | --- | --- | --- |
| `SystemRequirements` | `Python (>= 2.7.0)` | `TensorFlow (URL)` | *none* | *none* | *none* |
| reticulate dep | n/a | `Imports` | `Imports (>= 1.42.0)` | `Imports (>= 1.6)` | `Imports` |
| `VignetteBuilder` | `knitr` | *none* (no vignettes) | `knitr` | **`R.rsp`** | `knitr` |
| Vignette strategy | **0 executable chunks**, hand-pasted output | n/a | **precomputed** from Rbuildignored `vignettes-src/` | **`.asis` static HTML** | `eval = FALSE` per chunk |
| Test gating | whole suite gated on `NOT_CRAN`; `test_that()` shadowed to add `skip_on_cran()` + `skip_if_no_python()` | `skip_if_no_tensorflow()` via `py_module_available()` | `helper-skips.R` | `skip_on_cran()` + `skip_on_os()` + `try_spacy_initialize()` | `skip_on_cran()`; Python paths untested |
| Install helper | `py_install()`, `install_python()`, `install_miniconda()`, `virtualenv_create()` | `install_tensorflow()` (+ newer `py_require_tensorflow()`) | `install_keras()` | `spacy_install()` / `_upgrade()` / `_uninstall()` | `install_python_pkgs()` / `install_kats()` / `install_pyhctsa()` |
| Helper docs | `\dontrun{}` | `\dontrun{}` | `\dontrun{}` | `\dontrun{}` | `\dontrun{}` |
| Env location | `~/.virtualenvs` (`WORKON_HOME`) or `RETICULATE_VIRTUALENV_ROOT` | named venv `"r-tensorflow"` | named venv `"r-keras"` | named venv `"r-spacyr"`, overridable via `SPACY_PYTHON` | **user must pass `venv` and `python` explicitly** |

**What they have in common** **[VERIFIED across all five]**:

1. **Nothing Python-dependent executes during `R CMD build` or `R CMD check`.** Not one example, not
   one vignette chunk, not one un-skipped test. This is the whole trick. Everything else is detail.
2. **`\dontrun{}` universally** for install helpers. Zero use of `\donttest{}` for Python installs.
3. **Installation is never automatic.** No `.onLoad` install, no install-on-first-use. The user calls
   an exported function, or (post-reticulate-1.41) declares requirements with `py_require()` and
   reticulate resolves them lazily on first Python use.
4. **A named, stable environment** (`r-tensorflow`, `r-keras`, `r-spacyr`) with an env-var escape
   hatch, rather than a path the package invents.
5. **`.Rbuildignore` carries the build machinery**, not the package: `vignettes-src`, `tools`,
   `cran-comments.md`, `CRAN-SUBMISSION`, `revdep`, `.github`, `__pycache__`, `*.pyc`. Note
   reticulate and keras3 both ignore `__pycache__`/`*.pyc` explicitly **[VERIFIED]** — worth copying
   if any Python artifacts can land in the source tree.

One notable difference: **theft pushes the choice onto the user** — `install_python_pkgs(venv, python)`
has no defaults, so the package never picks a filesystem location or an interpreter on its own. That
is the most conservative possible answer to the filesystem question below.

---

## Q5. The install helper: behaviour under check, and where it may write

### 5.1 The filesystem rule, verbatim

**[VERIFIED]**, CRAN Repository Policy:

> "Packages should not write in the user's home filespace (including clipboards), nor anywhere else on
> the file system apart from the R session's temporary directory (or during installation in the
> location pointed to by `TMPDIR`: and such usage should be cleaned up). Installing into the system's
> R installation (e.g., scripts to its `bin` directory) is not allowed."
>
> "**Limited exceptions may be allowed in interactive sessions if the package obtains confirmation from
> the user.**"
>
> "For R version 4.0 or later (hence a version dependency is required or only conditional use is
> possible), packages may store user-specific data, configuration and cache files in their respective
> user directories obtained from `tools::R_user_dir()`, provided that by default sizes are kept as
> small as possible and the contents are actively managed (including removing outdated material)."

So there are exactly **three** sanctioned write locations: session tempdir; `tools::R_user_dir()`
(R >= 4.0, small, actively managed); and anywhere else **only** in an interactive session **with
user confirmation**.

### 5.2 How the reference packages satisfy it

**They write to `~/.virtualenvs`, which is the user's home filespace, and they get away with it via
the interactive-consent exception.** **[VERIFIED]** `reticulate::virtualenv_root()`
([R/virtualenv.R](https://github.com/rstudio/reticulate/blob/main/R/virtualenv.R)):

```r
virtualenv_root <- function() {
  root <- Sys.getenv("RETICULATE_VIRTUALENV_ROOT", NA_character_)
  if (!is.na(root)) return(root)
  Sys.getenv("WORKON_HOME", unset = "~/.virtualenvs")
}
```

That CRAN noticed is visible in reticulate's own test setup
([tests/testthat/setup.R](https://github.com/rstudio/reticulate/blob/main/tests/testthat/setup.R))
**[VERIFIED]** — a commented-out teardown with the note:

```r
## CRAN reports we create a
# if (!exists("~/.virtualenvs"))
#   withr::defer(unlink("~/.virtualenvs", recursive = TRUE), teardown_env())
```

i.e. CRAN reported that the check run created `~/.virtualenvs`, and reticulate responded by making
sure its tests never reach that code at all (see the `NOT_CRAN` gate in §1.2).

For its *own* caches, reticulate does use the sanctioned path
([R/utils.R](https://github.com/rstudio/reticulate/blob/main/R/utils.R)) **[VERIFIED]**:

```r
reticulate_cache_dir <- function(...) {
  root <- if (getRversion() > "4.0") {
    tools::R_user_dir("reticulate", "cache")
  } else {
    path.expand(rappdirs::user_cache_dir("r-reticulate", NULL))
  }
  normalizePath(file.path(root, ...), mustWork = FALSE)
}
```

and `py_require()`'s ephemeral uv-managed environments live in
`tools::R_user_dir("reticulate", "cache")` **[VERIFIED]**, documented in `man/py_require.Rd`. So the
**`py_require()` path is the one that lands in a policy-sanctioned directory by construction**, while
the `install_*()`/virtualenv path lands in `~/.virtualenvs` and relies on the consent exception.

spacyr's consent implementation is the clean template
([R/spacy_install.R](https://github.com/quanteda/spacyr/blob/master/R/spacy_install.R)) **[VERIFIED]** —
note `ask = interactive()` as the default, and `utils::askYesNo()` before anything heavyweight:

```r
spacy_install <- function(version = "latest", lang_models = "en_core_web_sm",
                          ask = interactive(), force = FALSE, ...) {
  ...
  permission <- TRUE
  if (ask) {
    permission <- utils::askYesNo(paste0(
      "No suitable Python installation was found on your system. ",
      "Do you want to run `reticulate::install_python()` to install it?"))
  }
  if (permission) { ... } else { stop("Aborted by user") }
```

It also respects `RETICULATE_PYTHON` and a package-specific `SPACY_PYTHON` env var, so a user or CI
can redirect the environment entirely without touching `$HOME`.

### 5.3 reticulate actively blocks installs during `R CMD check`

**[VERIFIED]** This is the most directly reusable mechanic in this whole document, and it is not
widely known. Every reticulate install entry point calls `check_forbidden_install()` — verified call
sites in `R/install.R` (`py_install`), `R/install-python.R` (`install_python`), `R/virtualenv.R`
(`virtualenv_create`, `virtualenv_install`), `R/conda.R`, `R/miniconda.R` (`install_miniconda`).
From [R/package.R](https://github.com/rstudio/reticulate/blob/main/R/package.R):

```r
check_forbidden_install <- function(label) {
  # escape hatch for users who know, or claim to know, what they're doing
  envvar <- Sys.getenv("_RETICULATE_I_KNOW_WHAT_IM_DOING_", unset = NA)
  if (identical(tolower(envvar), "true")) return(FALSE)

  # if this is being called as part of R CMD check, then warn
  # (error in future versions)
  if (is_r_cmd_check()) {
    fmt <- "cannot install %s during R CMD check"
    warning(sprintf(fmt, label))
    return(TRUE)
  }
  FALSE
}
```

and the detector, from [R/utils.R](https://github.com/rstudio/reticulate/blob/main/R/utils.R):

```r
is_r_cmd_check <- function() {
  # if NOT_CRAN is set, this is likely devtools::check() -- allow it
  not_cran <- Sys.getenv("NOT_CRAN", unset = NA)
  if (identical(not_cran, "true")) return(FALSE)

  # if _R_CHECK_PACKAGE_NAME_ is set, then we must be running R CMD check
  package_name <- Sys.getenv("_R_CHECK_PACKAGE_NAME_", unset = NA)
  if (!is.na(package_name)) return(TRUE)

  FALSE
}
```

Two consequences. **[VERIFIED]** (a) `_R_CHECK_PACKAGE_NAME_` is a reliable, R-core-set signal that
you are inside `R CMD check`, usable by any package. (b) Today this only **warns** and execution
continues — the source comment says "error in future versions". **[INFERRED]** A warning emitted from
an example or test is not itself a check WARNING, but it is noise in the check log, and when
reticulate flips it to an error, any package that reaches an install path under check will start
failing. Do not rely on the guard; do not reach it.

### 5.4 Miscellaneous relevant constraints

**[VERIFIED]**, all CRAN Repository Policy:

- "Examples should run for no more than a few seconds each."
- "Checking the package should take as little CPU time as possible... Long-running tests and vignette
  code can be made optional for checking, **but do ensure that the checks that are left do exercise
  all the features of the package**." (This is the counter-pressure against skipping everything: CRAN
  wants *something* meaningfully tested. For querytest-r, the R-side surface — argument validation,
  condition classes, DBI plumbing against a stub — is testable without Python.)
- "If running a package uses multiple threads/cores it must never use more than two simultaneously."
- "Packages should not modify the global environment (user's workspace)." (Relevant to any
  `Sys.setenv(RETICULATE_PYTHON = ...)` in an install helper — spacyr only does that in `\dontrun`
  documentation, not in package code.)

---

## Gaps and things I could not confirm

Stated plainly, because two downstream tickets decide on this.

1. **"CRAN check machines have no network" is not a claim I could source.** No such statement exists
   in CRAN Repository Policy, Writing R Extensions, R Internals, or CRAN's URL-checks page (I read all
   four). The evidence is indirect: the policy's "fail gracefully if the resource is not available"
   language, and R-exts' "`--as-cran` ... works best if Internet access is available." **The safe
   engineering conclusion is unchanged** — assume no network — but the map should not treat "no
   network" as a quoted policy fact.
2. **Reviewer discretion is invisible.** Everything above is inferred from *published* packages. I
   have no visibility into submissions that were rejected, or into what CRAN said to theft's or
   pharmr's maintainer during review. A `git+https` install surviving in published packages proves it
   is not automatically disqualifying; it does not prove a *new* submission sails through.
3. **Python version availability on CRAN's check flavors: unknown.** Not verified, and not verifiable
   from public pages that I found.
4. **Whether pyenv/uv currently ship 3.14.3 builds for macOS-arm64 / Windows / Linux: not tested.**
   This is empirical and cheap; it belongs in a prototype, not a literature review.
5. **`skip_if_no_python()` is not exported by reticulate.** Verified by reading
   `R/testthat-helpers.R`. Any package wanting it must write its own — a small thing, but the ticket
   named it as if it were an available API.
6. **The `.Rmd.orig` convention has no R-core documentation.** It is convention only, however
   widespread (391 CRAN packages reference it). Nothing in R-exts blesses it.
7. **I did not audit `keras3`'s `tools/knit.R`** or reproduce a full precompute cycle end to end.

---

## Implications for querytest-r

The evidence supports several coherent designs. **Choosing between them is #10's and #11's job, not
this document's.** What follows is the option space with its verified costs, not a recommendation.

### The one thing that is not optional

**[VERIFIED across every package examined]** Whatever is decided about install source, hosting, or
Python floor, `--as-cran` cleanliness requires that **no code path touching Python executes during
`R CMD build` or `R CMD check`**. Concretely, in every design below:

- `install_querytest()` and anything that can reach it: `\dontrun{}`, never `\donttest{}` — because
  `--as-cran` sets `_R_CHECK_DONTTEST_EXAMPLES_=true` and runs `\donttest` blocks.
- `analyze()` / `render_mocked()` / `run_mocked()` examples: they need a live Python `querytest` to
  produce output, so they are `\dontrun{}` too — unless the R-native surface can demonstrate
  something without crossing the bridge.
- Tests: `skip_on_cran()` **and** a locally-defined `skip_if_no_querytest_py()` capability guard.
  reticulate's belt-and-braces variant — gating the whole suite on an env var, or shadowing
  `test_that()` — is available if the surface is large enough to make per-test discipline unreliable.
- Vignettes: one of the four attested strategies (§1.3).
- The R-side surface that does *not* need Python (argument validation, condition classes, the DBI
  layer against a canned SQL string, mock-shape checking) should be genuinely tested on CRAN, to
  honour "do ensure that the checks that are left do exercise all the features of the package."

### Option space for the install source (input to #11)

**A. Keep `git+https` at a pinned ref, with an `install_querytest()` helper.**
Precedent: theft (GitHub-only Python packages, current, OK on all flavors), pharmr (pinned commit
SHA). Policy fit: the only directly relevant policy sentence — "do ensure that the download is of a
fixed version rather than the latest" — is *satisfied* by pinning; https is satisfied by definition.
Costs: users need `git` on `PATH` for pip to resolve a VCS URL; no wheels, so the source must build;
reviewer discretion is an unquantifiable residual risk (§Gaps 2).

**B. Publish querytest to PyPI and install from there.**
Removes the VCS question entirely and matches the overwhelming majority of prior art. Costs: a
publishing pipeline and release discipline on the Python side, which is work outside this map. Note
this does *not* relax any of the check-time requirements above — reticulate, tensorflow, keras3 and
spacyr all install from PyPI and still skip everything at check time.

**C. Hybrid, pharmr-style.** Default install path from PyPI, `version = "devel"` path from a pinned
`git+https` ref. This is exactly what pharmr ships today. Presupposes B.

**D. `py_require()` instead of an install helper.**
The map has already settled *against* this ("Python runtime: an explicit `install_querytest()`
helper... not `reticulate::py_require()`"), so this is noted only for completeness and because two
verified facts bear on that settled row: (i) `py_require()` accepts `git+https` sources — laminr is a
current CRAN package doing precisely that; (ii) `py_require()`'s ephemeral environments live in
`tools::R_user_dir("reticulate", "cache")`, the *policy-sanctioned* location, whereas
`install_*()` + `virtualenv_create()` writes to `~/.virtualenvs`, which relies on the
interactive-consent exception. If #11 wants to revisit the settled row, those are the two facts that
would motivate it. It is not this ticket's call.

### Option space for `install_querytest()`'s filesystem behaviour (input to #10)

The current `DESCRIPTION` already declares `SystemRequirements: Python (>= 3.14.3)`, which §3 shows is
conventionally formatted, unenforced by any tooling, and would be the highest Python floor on CRAN.
Independent of that:

1. **Named default venv + env-var override + `ask = interactive()`** — the spacyr shape. Writes to
   `~/.virtualenvs/r-querytest` under the consent exception; `QUERYTEST_PYTHON` / `RETICULATE_PYTHON`
   redirect it. Most user-friendly; relies on the exception.
2. **No defaults; user supplies `venv` and `python`** — the theft shape. The package never chooses a
   filesystem location, so the consent question does not arise. Least friendly, most conservative.
3. **`tools::R_user_dir("querytest", "cache")` as the venv root** — the only option that is squarely
   inside the policy's sanctioned list without invoking the exception. Requires `R (>= 4.0)` in
   `Depends`, and the policy's "sizes are kept as small as possible and the contents are actively
   managed" clause implies shipping an uninstall/cleanup function. I found **no prior art** for a
   reticulate-backed package putting a venv here — reticulate uses it for uv caches, not user venvs —
   so this is the untrodden path.

In all three, `check_forbidden_install()`-style self-defence is cheap and worth copying:
`_R_CHECK_PACKAGE_NAME_` being set is a reliable "I am inside `R CMD check`" signal, and an early
`stop()`/`return()` on it costs nothing.

### Two things that may deserve their own tickets

- **Verify pyenv/uv can actually obtain Python 3.14.3 on macOS-arm64, Windows and Linux.** Empirical,
  cheap, and it sharpens the map's existing "Windows and macOS-ARM specifics" open item. Note
  `reticulate::install_python()`'s own default is still `"3.12:latest"`.
- **Re-check whether the 3.14.3 floor is a genuine requirement of querytest-py.** If the Python
  package works on 3.12, dropping the floor removes a real user-facing cost (no CRAN package
  currently declares above 3.12) at no cost to this map. That is a querytest-py question, not an
  R-side one, but it is where the friction actually lives.

---

## Sources

**Primary — R / CRAN documentation**

- CRAN Repository Policy — <https://cran.r-project.org/web/packages/policies.html>
- Writing R Extensions — <https://cran.r-project.org/doc/manuals/r-release/R-exts.html>
  (§1.1.1 DESCRIPTION, §1.3.1 Checking packages, §1.4.2 Non-Sweave vignettes, §2.1.1 Documenting functions)
- R Internals, "Tools" (the `_R_CHECK_*` variables) — <https://cran.r-project.org/doc/manuals/r-release/R-ints.html>
- CRAN URL checks — <https://cran.r-project.org/web/packages/URL_checks.html>
- CRAN check results pages — `https://cran.r-project.org/web/checks/check_results_<pkg>.html`
- `tools::CRAN_package_db()`, 24,422 packages, retrieved 2026-07-25

**Primary — package sources (branch tip / CRAN mirror, 2026-07-25)**

- reticulate — <https://github.com/rstudio/reticulate> (`DESCRIPTION`, `.Rbuildignore`, `R/install.R`,
  `R/install-python.R`, `R/virtualenv.R`, `R/utils.R`, `R/package.R`, `R/testthat-helpers.R`,
  `R/py_require.R`, `tests/testthat.R`, `tests/testthat/setup.R`, `vignettes/*.Rmd`)
- tensorflow — <https://github.com/rstudio/tensorflow> (`DESCRIPTION`, `R/install.R`,
  `tests/testthat/helper-utils.R`, `tests/testthat/setup.R`)
- keras3 — <https://github.com/rstudio/keras3> (`DESCRIPTION`, `.Rbuildignore`, `R/install.R`,
  `vignettes/`, `vignettes-src/`)
- spacyr — <https://github.com/quanteda/spacyr> (`DESCRIPTION`, `R/spacy_install.R`,
  `tests/testthat/utils.R`, `tests/testthat/test-1-spacy_initialize.R`,
  `tests/testthat/test-7-spacy-install.R`, `vignettes/using_spacyr.html.asis`)
- theft — <https://github.com/cran/theft> (`DESCRIPTION`, `R/installs.R`, `man/install_python_pkgs.Rd`,
  `tests/testthat/test-calculate_features.R`, `vignettes/theft.Rmd`)
- pharmr — <https://github.com/cran/pharmr> (`R/install.R`)
- laminr — <https://github.com/cran/laminr> (`R/require.R`)
- mglasso, dgpsi, fastai, rdataretriever, kerastuneR — CRAN mirror, `R/` sources
- testthat — <https://github.com/r-lib/testthat> (`R/skip.R`)

**Primary — other**

- Python release history — <https://www.python.org/downloads/>
