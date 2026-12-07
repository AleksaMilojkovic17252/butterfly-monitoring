// The calls to the Moving Features API. All go to this dev server, whose proxy adds the credential.

const ROOT = "/api/v1/mf";

export type Collection = "focal-follows" | "observer-routes";

// Only the members the viewer reads.
export interface Feature {
  id: string;
  time: [string, string];
  properties: Record<string, unknown>;
}

export interface MovingPoint {
  datetimes: string[];
  coordinates: [number, number][]; // [longitude, latitude]
}

export interface SpeedSequence {
  datetimes: string[];
  values: number[];
}

// A page of a list, with the list under the name K.
type Page<K extends string, T> = { links: { rel: string; href: string }[] } & Record<K, T[]>;

async function getJson<T>(path: string): Promise<T> {
  // "omit": on a 401 the browser must not open its own login box.
  const response = await fetch(path, { credentials: "omit" });
  if (!response.ok) {
    const hint = response.status === 401 || response.status === 403 ? " (check OGC_AUTH)" : "";
    throw new Error(`${response.status} for ${path}${hint}`);
  }
  return response.json();
}

// The `member` lists of every page, following the `next` links. A link names the API's own host,
// so only its path and query are used and the request stays behind the proxy.
async function getAllPages<T, K extends string>(path: string, member: K): Promise<T[]> {
  const all: T[] = [];
  let next = path;
  while (next) {
    const body: Page<K, T> = await getJson<Page<K, T>>(next);
    all.push(...body[member]);
    const link = body.links.find((l) => l.rel === "next");
    if (!link) break;
    const url = new URL(link.href);
    next = url.pathname + url.search;
  }
  return all;
}

export function listFeatures(collection: Collection) {
  return getAllPages<Feature, "features">(`${ROOT}/collections/${collection}/items?limit=100`, "features");
}

// The track: MF-JSON MovingPoints, one per stretch without a GPS gap.
export function trackSequences(collection: Collection, featureId: string) {
  return getAllPages<MovingPoint, "geometrySequence">(
    `${ROOT}/collections/${collection}/items/${featureId}/tgsequence?limit=100`,
    "geometrySequence",
  );
}

// The `speed` property: Step value sequences in m/s.
export async function speedSequences(collection: Collection, featureId: string) {
  const body = await getJson<{ valueSequence: SpeedSequence[] }>(
    `${ROOT}/collections/${collection}/items/${featureId}/tproperties/speed`,
  );
  return body.valueSequence;
}
