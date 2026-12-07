# OGC interoperability evaluation (T070, T095)

Evidence that standard clients can use the data published by pygeoapi. Results: [results.md](results.md) (Part 1, T070) and
[part2-results.md](part2-results.md) (Part 2: SensorThings, EDR, Moving Features, T095, [below](#part-2-sensorthings-edr-moving-features-t095)).
All commands are fish, from the repository root. The token is a personal admin token (`docs/setup/ogc-access.md`);
scripts read it from the environment and never print it.

## Python notebook

```fish
python -m venv evaluation/.venv
evaluation/.venv/bin/pip install -r evaluation/requirements.txt
# One-off: the credential file, chmod 600. The notebook reads the token only from it (no environment variable)
printf 'Authorization: Token %s\n' <key> > ~/.ogc-header; chmod 600 ~/.ogc-header
evaluation/.venv/bin/jupyter lab evaluation/interop/ogc-clients.ipynb   # or open the notebook in VSCodium
```

Run all cells and save the notebook with its outputs. Check that the token is not in it: `grep -c "Token " evaluation/interop/ogc-clients.ipynb` should only count code lines.

## R

```fish
sudo pacman -S r   # sf (and so gdal, geos, proj, udunits) is not needed: the script uses httr2 and ggplot2
mkdir -p ~/.local/share/R/library; set -x R_LIBS_USER ~/.local/share/R/library   # /usr/lib/R/library is not writable
Rscript -e 'install.packages(c("httr2","jsonlite","ggplot2"), lib=Sys.getenv("R_LIBS_USER"), repos="https://cloud.r-project.org")'
env OGC_KEY=<key> Rscript evaluation/interop/phenology.R   # with R_LIBS_USER still set
```

Writes `evaluation/interop/phenology.png` and prints rows read and `numberMatched`.

## QGIS

Steps and screenshot names: see the checklist in `results.md`. Connection setup: `docs/setup/ogc-access.md` § QGIS.

## OGC CITE (`ets-ogcapi-features10`, TEAM Engine)

The `test` compose profile holds a second pygeoapi (`pygeoapi-cite`, links point at itself, no nginx, no auth) and the
suite (`ets-features`, `http://localhost:8081/teamengine`). A plain `up` starts neither.

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
$DC --profile test up -d pygeoapi-cite ets-features        # the suite needs about 30 s to start
set U 'http://localhost:8081/teamengine/rest/suites/ogcapi-features-1.0/run?iut=http%3A%2F%2Fpygeoapi-cite%3A5000%2Fogc&noofcollections=-1'
curl -s -u ogctest:ogctest -H 'Accept: application/xml' -o evaluation/interop/cite/testng-results.xml $U
curl -s -u ogctest:ogctest -H 'Accept: application/rdf+xml' -o evaluation/interop/cite/earl.rdf $U
python3 -I evaluation/interop/cite/make_report.py evaluation/interop/cite/testng-results.xml evaluation/interop/cite/report.html
$DC --profile test stop pygeoapi-cite ets-features
```

`noofcollections=-1` tests all collections (the default is 3). TEAM Engine REST answers XML and EARL only (`text/html` gives 406),
so `report.html` is a summary built from the XML by `evaluation/interop/cite/make_report.py`. `testng-results.xml` is gitignored (3.4 MB, regenerable); `earl.rdf` and `report.html` are kept.

## Part 2: SensorThings, EDR, Moving Features (T095)

Results: [part2-results.md](part2-results.md). Same virtual environment and header file as above
(`pip install -r evaluation/requirements.txt` again: T095 pinned four packages that were already there).

| File | What |
|---|---|
| `part2_clients.py` | The client functions: SensorThings lists, EDR queries and a CoverageJSON reader, MF-JSON schema checks |
| `part2-clients.ipynb` | Runs them: SensorThings, every EDR query, the same EDR code against FMI, every MF path validated |
| `timing.py` | p50/p95 of typical requests, writes `part2-timing.csv` |
| `QGIS-PART2.md` | The QGIS checks, step by step (SensorThings provider, EDR plugin) |
| `mf-schemas/` | OGC's JSON schemas (API – Moving Features Part 1, MF-JSON 1.0 Prism), as on schemas.opengis.net |
| `cite-sta/`, `cite-edr/` | The two CITE runs: `testng-results.xml`, `earl.rdf`, `report.html` |

### Notebook and timing

```fish
cd evaluation/interop
../.venv/bin/jupyter nbconvert --to notebook --execute --inplace part2-clients.ipynb   # or open it and Run All
grep -n "Token " part2-clients.ipynb    # only the `Token <key>` placeholder in the intro: the token is never printed
cd ../..
evaluation/.venv/bin/python evaluation/interop/timing.py   # about 2 minutes; prints the Markdown table for part2-results.md
```

(`../.venv/bin/python` from `evaluation/interop` works too, but Python warns about the relative `sys.prefix`.)

The notebook runs from `evaluation/interop/` (it imports `part2_clients.py`). The FMI part needs the Internet and no
key; nothing of ours is sent to FMI. `mf-schemas/` is filled on first use from schemas.opengis.net; the committed
copy makes later runs offline.

### OGC CITE: SensorThings 1.0 and EDR 1.0

Both suites are in the `test` profile. `ets-edr` tests `pygeoapi-cite` (as `ets-features` does). `ets-sta` tests
`frost-cite`, a second FROST on the same database whose service root has absolute URLs (the suite refuses `frost`'s
relative ones). Anonymous clients cannot write to FROST, but run the SensorThings suite **at level 1 only**
(`ics=1`): level 2 creates, changes and deletes entities, and level 3 (filtering) first creates its own and ends by
deleting every Thing.

```fish
set DC docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml
$DC --profile test up -d pygeoapi-cite ets-edr frost-cite ets-sta    # wait about 40 s for TEAM Engine

set E 'http://localhost:8082/teamengine/rest/suites/ogcapi-edr10/run?iut=http%3A%2F%2Fpygeoapi-cite%3A5000%2Fogc&apiDefinition=http%3A%2F%2Fpygeoapi-cite%3A5000%2Fogc%2Fopenapi%3Ff%3Djson&noofcollections=20'
curl -s -u ogctest:ogctest -H 'Accept: application/xml' -o evaluation/interop/cite-edr/testng-results.xml $E
curl -s -u ogctest:ogctest -H 'Accept: application/rdf+xml' -o evaluation/interop/cite-edr/earl.rdf $E

set S 'http://localhost:8083/teamengine/rest/suites/sta10/run?iut=http%3A%2F%2Ffrost-cite%3A8080%2FFROST-Server%2Fv1.0&ics=1'
curl -s -u ogctest:ogctest -H 'Accept: application/xml' -o evaluation/interop/cite-sta/testng-results.xml $S
curl -s -u ogctest:ogctest -H 'Accept: application/rdf+xml' -o evaluation/interop/cite-sta/earl.rdf $S

for d in cite-edr cite-sta
    python3 -I evaluation/interop/cite/make_report.py evaluation/interop/$d/testng-results.xml evaluation/interop/$d/report.html
end
$DC --profile test stop pygeoapi-cite ets-edr frost-cite ets-sta
```

`noofcollections=20` (more than the server has): with `-1` this suite tests no query at all ("Increase the number
of collections to parse"), unlike `ets-features`. Each run takes under 10 s.
