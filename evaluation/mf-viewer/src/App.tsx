import { useEffect, useState } from "react";
import { listFeatures, speedSequences, trackSequences } from "./mfApi";
import type { Collection, Feature } from "./mfApi";
import { toPieces, toSpeeds } from "./track";
import type { Track } from "./track";
import TrackMap from "./TrackMap";
import TrackSlider from "./TrackSlider";

const COLLECTIONS: Collection[] = ["focal-follows", "observer-routes"];

// What a feature is called in the list.
function featureName(collection: Collection, feature: Feature) {
  const p = feature.properties;
  const what =
    collection === "focal-follows"
      ? [p.taxon, p.individual_label].filter(Boolean).join(" · ")
      : p.transect_code;
  return `${what} · ${new Date(feature.time[0]).toLocaleString()}`;
}

export default function App() {
  const [collection, setCollection] = useState<Collection>(COLLECTIONS[0]);
  const [features, setFeatures] = useState<Feature[] | null>(null);
  const [selected, setSelected] = useState<Feature | null>(null);
  // The loaded track of the selected feature.
  const [track, setTrack] = useState<Track | null>(null);
  const [time, setTime] = useState(0);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    // `current` drops an answer that arrives after the choice has changed.
    let current = true;
    setFeatures(null);
    setSelected(null);
    setError(null);
    listFeatures(collection)
      .then((list) => current && setFeatures(list))
      .catch((e: Error) => current && setError(e.message));
    return () => {
      current = false;
    };
  }, [collection]);

  useEffect(() => {
    let current = true;
    setTrack(null);
    if (!selected) return undefined;
    setError(null);
    Promise.all([trackSequences(collection, selected.id), speedSequences(collection, selected.id)])
      .then(([sequences, speeds]) => {
        if (!current) return;
        const pieces = toPieces(sequences);
        setTrack({ featureId: selected.id, pieces, speeds: toSpeeds(speeds) });
        setTime(pieces.length ? pieces[0].times[0] : 0);
      })
      .catch((e: Error) => {
        if (!current) return;
        setError(e.message);
        // So that clicking the same feature again tries again.
        setSelected(null);
      });
    return () => {
      current = false;
    };
  }, [selected]);

  return (
    <div className="app">
      <aside>
        <label>
          Collection{" "}
          <select value={collection} onChange={(e) => setCollection(e.target.value as Collection)}>
            {COLLECTIONS.map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </label>
        {error && <p className="error">{error}</p>}
        <p>{features ? `${features.length} features` : error ? "" : "Loading…"}</p>
        <ul className="features">
          {features?.map((f) => (
            <li key={f.id}>
              <button
                className={selected?.id === f.id ? "selected" : ""}
                onClick={() => setSelected(f)}
              >
                {featureName(collection, f)}
              </button>
            </li>
          ))}
        </ul>
        {selected && (
          <table>
            <tbody>
              {Object.entries(selected.properties).map(([name, value]) => (
                <tr key={name}>
                  <th>{name}</th>
                  <td>{String(value ?? "–")}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </aside>
      <main>
        <TrackMap track={track} time={time} />
        <TrackSlider key={track?.featureId} track={track} time={time} onChange={setTime} />
      </main>
    </div>
  );
}
