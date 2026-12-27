# When does a species fly? Butterflies per km walked, week by week.
# Plain R, no packages needed.
species <- "Pyrgus armoricanus"   # change this
folder  <- "project"              # the unzipped project bundle

visits  <- read.csv(file.path(folder, "survey_visits.csv"), na.strings = c("NA", ""))
records <- read.csv(file.path(folder, "butterfly_observations.csv"), na.strings = c("NA", ""))

# 1. Keep the valid visits: finished, good weather (or a reason), enough of the route walked.
finished <- visits$status %in% c("completed", "synced", "reviewed", "locked")
weather  <- tolower(visits$weather_suitable) %in% "true" | !is.na(visits$weather_missing_reason)
covered  <- !is.na(visits$route_coverage_pct) & visits$route_coverage_pct >= 80   # your protocol's minimum
valid    <- visits[finished & weather & covered, ]

# 2. Count the species on each of those visits. Only records of the standard walk.
own    <- records[records$source == "transect" & records$effective_taxon_scientific_name == species, ]
counts <- tapply(own$count, own$survey_visit_id, sum)

# 3. Join them. A visit without the species is a real zero, not a missing value.
valid$butterflies <- as.numeric(counts[valid$id])
valid$butterflies[is.na(valid$butterflies)] <- 0
valid$km <- valid$distance_walked_m / 1000

# 4. Add up per week, then divide by the km walked in that week.
valid$week <- as.integer(format(as.Date(substr(valid$started_at, 1, 10)), "%V"))
weeks <- aggregate(cbind(butterflies, km) ~ week, data = valid, FUN = sum)
weeks$visits <- as.integer(table(valid$week)[as.character(weeks$week)])
weeks$per_km <- round(weeks$butterflies / weeks$km, 2)
print(weeks)
write.csv(weeks, "flight_period.csv", row.names = FALSE)

# 5. Draw it.
png("flight_period.png", width = 1200, height = 600, res = 150)
plot(weeks$week, weeks$per_km, type = "o", pch = 16, lwd = 2, col = "#2a78d6",
     ylim = c(0, max(weeks$per_km)), xlab = "Week of the year", ylab = "", bty = "n", las = 1,
     main = paste0(species, ": butterflies per km walked"))
dev.off()
