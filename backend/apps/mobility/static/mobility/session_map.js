// Read-only map of a focal follow on its admin page (T089): the line, a dot per position and a
// labelled circle per event. Pan and zoom only.
/* global ol */
"use strict";
{
    const lineStyle = new ol.style.Style({
        stroke: new ol.style.Stroke({color: "#c2255c", width: 2}),
    });
    const pointStyle = new ol.style.Style({
        image: new ol.style.Circle({radius: 3, fill: new ol.style.Fill({color: "#c2255c"})}),
    });

    function eventStyle(feature) {
        return new ol.style.Style({
            image: new ol.style.Circle({
                radius: 7,
                fill: new ol.style.Fill({color: "#e8590c"}),
                stroke: new ol.style.Stroke({color: "#fff", width: 2}),
            }),
            text: new ol.style.Text({
                text: feature.get("label"),
                offsetY: -16,
                fill: new ol.style.Fill({color: "#000"}),
                stroke: new ol.style.Stroke({color: "#fff", width: 3}),
            }),
        });
    }

    function drawSessionMap(element) {
        const shapes = JSON.parse(document.getElementById(element.dataset.shapesId).textContent);
        const format = new ol.format.GeoJSON();
        const projections = {dataProjection: "EPSG:4326", featureProjection: "EPSG:3857"};
        const extent = ol.extent.createEmpty();

        function layerOf(features, style) {
            const source = new ol.source.Vector({features});
            if (features.length) {
                ol.extent.extend(extent, source.getExtent());
            }
            return new ol.layer.Vector({source, style});
        }

        function featuresOf(geometry) {
            return geometry ? [new ol.Feature(format.readGeometry(geometry, projections))] : [];
        }

        const layers = [
            new ol.layer.Tile({source: new ol.source.OSM()}),
            layerOf(featuresOf(shapes.line), lineStyle),
            layerOf(featuresOf(shapes.points), pointStyle),
            layerOf(format.readFeatures(shapes.events, projections), eventStyle),
        ];
        const map = new ol.Map({target: element, layers, view: new ol.View()});
        map.getView().fit(extent, {padding: [30, 30, 30, 30], maxZoom: 19});
    }

    document.addEventListener("DOMContentLoaded", () => {
        document.querySelectorAll(".session_map").forEach(drawSessionMap);
    });
}
