# When does a species fly? Butterflies per km walked, week by week.
# Needs Python with pandas and matplotlib:  pip install pandas matplotlib
import pandas as pd
import matplotlib.pyplot as plt

SPECIES = "Pyrgus armoricanus"   # change this
FOLDER = "project"               # the unzipped project bundle

visits = pd.read_csv(f"{FOLDER}/survey_visits.csv")
records = pd.read_csv(f"{FOLDER}/butterfly_observations.csv")

# 1. Keep the valid visits: finished, good weather (or a reason), enough of the route walked.
finished = visits["status"].isin(["completed", "synced", "reviewed", "locked"])
weather = (visits["weather_suitable"].astype(str).str.lower() == "true") | visits["weather_missing_reason"].notna()
covered = visits["route_coverage_pct"] >= 80   # your protocol's minimum
valid = visits[finished & weather & covered].copy()

# 2. Count the species on each of those visits. Only records of the standard walk.
own = records[(records["source"] == "transect") & (records["effective_taxon_scientific_name"] == SPECIES)]
counts = own.groupby("survey_visit_id")["count"].sum()

# 3. Join them. A visit without the species is a real zero, not a missing value.
valid["butterflies"] = valid["id"].map(counts).fillna(0)
valid["km"] = valid["distance_walked_m"] / 1000

# 4. Add up per week, then divide by the km walked in that week.
valid["week"] = pd.to_datetime(valid["started_at"], format="ISO8601", utc=True).dt.isocalendar().week
weeks = valid.groupby("week").agg(visits=("id", "size"), km=("km", "sum"), butterflies=("butterflies", "sum"))
weeks["per_km"] = (weeks["butterflies"] / weeks["km"]).round(2)
print(weeks.round(2))
weeks.to_csv("flight_period.csv")

# 5. Draw it.
fig, ax = plt.subplots(figsize=(8, 4))
ax.plot(weeks.index, weeks["per_km"], color="#2a78d6", linewidth=2, marker="o", markersize=8,
        markeredgecolor="white", markeredgewidth=2, clip_on=False)
ax.set_title(f"{SPECIES}: butterflies per km walked", loc="left")
ax.set_xlabel("Week of the year")
ax.set_ylim(bottom=0)
ax.grid(axis="y", color="#e1e0d9", linewidth=1)
ax.set_axisbelow(True)
ax.spines[["top", "right", "left"]].set_visible(False)
ax.tick_params(length=0)
fig.tight_layout()
fig.savefig("flight_period.png", dpi=150)
