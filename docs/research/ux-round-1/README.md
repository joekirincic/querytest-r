# UX round 1: simulated users (2026-11-25)

Two agents role-played users who had never seen the package. Each worked only from the installed help pages and vignettes of the `poc` branch at `c4a76f9`:

- **[Data analyst](analyst/REPORT.md)**: writes Postgres and Snowflake metric queries and works in the tidyverse. Verdict: adopt with caveats; not yet for the team.
- **[Data engineer](engineer/REPORT.md)**: owns dbt-style pipelines on Postgres, Redshift and BigQuery, and reviews dependencies like PRs. Verdict: request changes; fine for a pilot.

Each directory holds the persona's scripts (`NN_*.R`) and their raw output (`NN_*.out`). Every claim in a report is backed by one of them. The scripts expect the package installed in a scratch library (`R_LIBS=...`); adjust that path to rerun them.

These are simulations, not real users. Treat them as a structured heuristic review, and validate the conclusions with real users before treating them as settled.

The resulting work is tracked on the wayfinder map (querytest-r#1) and on querytest-py's issue tracker.
