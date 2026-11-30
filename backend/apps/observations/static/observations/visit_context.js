// Add butterfly observation: once a survey visit is chosen, draw its transect on the map and limit
// the transect section and plant record lookups to what the visit allows. The URL comes from the
// visit field's data-context-url, with a zero UUID standing in for the visit id.
/* global ol */
"use strict";
document.addEventListener("DOMContentLoaded", () => {
    const input = document.getElementById("id_survey_visit");
    if (!input || !input.dataset.contextUrl) {
        return; // not the add page
    }
    const zeroId = "00000000-0000-0000-0000-000000000000";
    // Django's own point widget keeps itself in this global.
    const mapWidget = window.geodjango_geometry;
    // Each lookup field with its magnifying-glass link, and the link as the page came.
    const lookups = ["transect_section", "host_plant_record", "nectar_plant_record"]
        .map((name) => ({
            name,
            field: document.getElementById(`id_${name}`),
            link: document.getElementById(`lookup_id_${name}`),
        }))
        .filter((lookup) => lookup.field && lookup.link)
        .map((lookup) => ({...lookup, href: lookup.link.getAttribute("href")}));
    let chosen = null; // what the last visit that loaded allows
    let latest = 0; // the number of the newest request, so a slower older one is ignored
    let transectLayer = null;

    // A sentence under the visit field, so a visit that gives nothing does not fail silently.
    function warn(text) {
        const row = input.closest(".form-row");
        let note = row.querySelector(".visit-context-warning");
        if (!text) {
            note?.remove();
            return;
        }
        if (!note) {
            note = document.createElement("p");
            note.className = "errornote visit-context-warning";
            note.setAttribute("role", "alert");
            row.append(note);
        }
        note.textContent = text;
    }

    // The transect, dashed, under the observation's point. It is not saved, and the point does
    // not snap to it: a butterfly is where it was seen.
    function drawTransect(geometry) {
        if (!mapWidget) {
            return;
        }
        if (!transectLayer) {
            transectLayer = new ol.layer.Vector({
                source: new ol.source.Vector(),
                style: new ol.style.Style({
                    stroke: new ol.style.Stroke({color: "#417690", width: 4, lineDash: [10, 8]}),
                }),
            });
            mapWidget.map.addLayer(transectLayer);
        }
        const source = transectLayer.getSource();
        source.clear();
        if (!geometry) {
            return;
        }
        const line = new ol.format.GeoJSON().readGeometry(geometry, {
            dataProjection: "EPSG:4326",
            featureProjection: mapWidget.map.getView().getProjection(),
        });
        source.addFeature(new ol.Feature(line));
        const extent = line.getExtent().slice();
        for (const feature of mapWidget.featureCollection.getArray()) {
            ol.extent.extend(extent, feature.getGeometry().getExtent());
        }
        mapWidget.map.getView().fit(extent, {padding: [40, 40, 40, 40], maxZoom: 18});
    }

    function filterLookups(context) {
        for (const lookup of lookups) {
            const url = new URL(lookup.href, window.location.href);
            for (const [name, value] of Object.entries(context ? context.lookups[lookup.name] : {})) {
                url.searchParams.set(name, value);
            }
            lookup.link.setAttribute("href", url.pathname + url.search);
        }
    }

    // Empty a choice that belonged to the previous visit's transect or project and cannot be
    // saved with the new one.
    function dropForeignChoices(previous, next) {
        for (const lookup of lookups) {
            const owner = lookup.name === "transect_section" ? "transect" : "project";
            if (previous[owner] !== next[owner] && lookup.field.value) {
                lookup.field.value = "";
                // The name Django shows next to a value the page came with.
                lookup.link.parentElement.querySelector("strong")?.remove();
            }
        }
    }

    async function showVisit() {
        const request = ++latest;
        const id = input.value.trim();
        let context = null;
        if (id) {
            const url = input.dataset.contextUrl.replace(zeroId, encodeURIComponent(id));
            try {
                const response = await fetch(url);
                context = response.ok ? await response.json() : null;
            } catch {
                context = null; // text that is no visit id gets an admin page back, not JSON
            }
        }
        if (request !== latest) {
            return;
        }
        if (context) {
            if (chosen) {
                dropForeignChoices(chosen, context);
            }
            chosen = context;
        }
        warn(
            id && !context
                ? "No transect to show: this visit is deleted or does not exist. Choose another one."
                : ""
        );
        filterLookups(context);
        drawTransect(context && context.geometry);
    }

    // The lookup popup reports its choice through jQuery, not a native event.
    django.jQuery(input).on("change", showVisit);
    showVisit(); // a form shown again after an error already has its visit
});
