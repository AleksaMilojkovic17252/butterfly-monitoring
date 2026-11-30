// Add station page (T078): changing the project clears the chosen transects and habitat
// feature, offers those of the new project, and draws its transects on the map. The URL comes
// from the project field's data-choices-url, with a zero UUID standing in for the project id. A
// saved station's project is read-only, so there is no field and this does nothing.
/* global ol */
"use strict";
document.addEventListener("DOMContentLoaded", () => {
    const project = document.getElementById("id_project");
    const habitat = document.getElementById("id_habitat_feature");
    if (!project || !habitat || !project.dataset.choicesUrl) {
        return;
    }
    const zeroId = "00000000-0000-0000-0000-000000000000";
    let shown = project.value;
    // Whether the two lists still have to be filled for the shown project. A page shown again
    // after an error comes with its lists and the admin's choices, which must stay.
    let listsPending = false;
    // Django's own point widget keeps itself in this global.
    const mapWidget = window.geodjango_geometry;
    let transectLayer = null;

    // Shown above the habitat and transect fields when the lists could not be loaded.
    const failure = document.createElement("p");
    failure.className = "errornote";
    failure.textContent =
        "The habitat polygons and transects of this project could not be loaded. " +
        "Check that you are still signed in. ";
    const retry = document.createElement("button");
    retry.type = "button";
    retry.className = "button";
    retry.textContent = "Try again";
    failure.append(retry);

    // The two boxes of Django's horizontal filter keep their rows in SelectBox's cache.
    function showTransects(rows) {
        SelectBox.cache.id_transects_from = rows.map((row) => ({
            value: row.id,
            text: row.label,
            displayed: 1,
        }));
        SelectBox.cache.id_transects_to = [];
        document.getElementById("id_transects_input").value = "";
        document.getElementById("id_transects_selected_input").value = "";
        SelectBox.redisplay("id_transects_from");
        SelectBox.redisplay("id_transects_to");
        SelectFilter.refresh_icons("id_transects");
        SelectFilter.refresh_filtered_warning("id_transects");
    }

    function showHabitats(rows) {
        habitat.replaceChildren(
            new Option("---------", ""),
            ...rows.map((row) => new Option(row.label, row.id)),
        );
        // Updates the view and change links next to the field.
        django.jQuery(habitat).trigger("change");
    }

    // The transects, dashed and named, under the station's point. The map zooms to them, or to
    // the project area while there are none. They are not saved, and the point does not snap to
    // them: a station stands where it stands.
    function drawTransects(transects, area) {
        if (!mapWidget) {
            return;
        }
        if (!transectLayer) {
            transectLayer = new ol.layer.Vector({
                source: new ol.source.Vector(),
                style: (feature) =>
                    new ol.style.Style({
                        stroke: new ol.style.Stroke({color: "#417690", width: 4, lineDash: [10, 8]}),
                        text: new ol.style.Text({
                            text: feature.get("code"),
                            font: "bold 13px sans-serif",
                            offsetY: -12,
                            fill: new ol.style.Fill({color: "#1d3a47"}),
                            stroke: new ol.style.Stroke({color: "#fff", width: 4}),
                        }),
                    }),
            });
            mapWidget.map.addLayer(transectLayer);
        }
        const view = mapWidget.map.getView();
        const format = new ol.format.GeoJSON();
        const read = (geometry) =>
            format.readGeometry(geometry, {
                dataProjection: "EPSG:4326",
                featureProjection: view.getProjection(),
            });
        const source = transectLayer.getSource();
        source.clear();
        source.addFeatures(
            transects.map((row) => new ol.Feature({geometry: read(row.geometry), code: row.code})),
        );
        let extent = null;
        if (transects.length) {
            extent = source.getExtent();
        } else if (area) {
            extent = read(area).getExtent();
        }
        if (extent) {
            view.fit(extent, {padding: [40, 40, 40, 40], maxZoom: 17});
        }
    }

    async function loadChoices() {
        const chosen = shown;
        failure.remove();
        if (!chosen) {
            return;
        }
        try {
            const response = await fetch(project.dataset.choicesUrl.replace(zeroId, chosen));
            if (!response.ok) {
                throw new Error(`HTTP ${response.status}`);
            }
            // An expired session answers with the login page, which is not JSON.
            const choices = await response.json();
            // The project may have been changed again while this answer was on its way.
            if (chosen === shown) {
                if (listsPending) {
                    showTransects(choices.transects);
                    showHabitats(choices.habitat_features);
                    listsPending = false;
                }
                drawTransects(choices.transects, choices.area);
            }
        } catch (error) {
            console.error(error);
            if (chosen === shown) {
                habitat.closest("fieldset").prepend(failure);
            }
        }
    }

    function showProject() {
        if (project.value === shown) {
            return;
        }
        shown = project.value;
        // Cleared at once, so nothing of the old project can be saved while the new lists load.
        showTransects([]);
        showHabitats([]);
        drawTransects([], null);
        listsPending = true;
        loadChoices();
    }

    retry.addEventListener("click", loadChoices);

    // The autocomplete (select2) reports changes through jQuery, not a native event.
    django.jQuery(project).on("change", showProject);
    loadChoices(); // a project that is already chosen: only the map is filled
});
