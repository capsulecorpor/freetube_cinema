import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, GetCommand, PutCommand } from "@aws-sdk/lib-dynamodb";
import { SSMClient, GetParametersCommand } from "@aws-sdk/client-ssm";

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const ssm = new SSMClient({});

const TABLE = process.env.CACHE_TABLE;
const CACHE_TTL_MS = Number(process.env.CACHE_TTL_MS || 3600000);
const MAX_YT_LOOKUPS_PER_SYNC = 10;

let cachedKeys = null;

async function getApiKeys() {
  if (cachedKeys) return cachedKeys;

  const res = await ssm.send(
    new GetParametersCommand({
      Names: [process.env.TMDB_PARAM_NAME, process.env.YOUTUBE_PARAM_NAME],
      WithDecryption: true,
    })
  );

  const byName = Object.fromEntries(res.Parameters.map((p) => [p.Name, p.Value]));
  cachedKeys = {
    tmdbKey: byName[process.env.TMDB_PARAM_NAME],
    youtubeKey: byName[process.env.YOUTUBE_PARAM_NAME],
  };
  return cachedKeys;
}

async function fetchJson(url) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`HTTP ${res.status} from ${url.split("?")[0]}`);
  return res.json();
}

async function lookupYoutubeVideoId(title, year) {
  if (!YT_KEY) return null;
  const q = encodeURIComponent(`${title} ${year} full movie`);
  const url =
    `https://www.googleapis.com/youtube/v3/search?part=snippet&type=video` +
    `&videoDuration=long&maxResults=1&q=${q}&key=${YT_KEY}`;
  try {
    const data = await fetchJson(url);
    return data.items?.[0]?.id?.videoId || null;
  } catch (err) {
    console.warn(`YouTube lookup failed for "${title}":`, err.message);
    return null;
  }
}

async function buildFreshCatalog(region = "US") {
  // 1. Load existing TMDB -> YouTube videoId map to conserve YouTube quota
  const ytMapRes = await ddb.send(
    new GetCommand({ TableName: TABLE, Key: { pk: "YT_VIDEO_MAP" } })
  );
  const ytMap = ytMapRes.Item?.map || {};
  let newLookups = 0;

  // 2. Fetch official TMDB genres
  const genreData = await fetchJson(
    `https://api.themoviedb.org/3/genre/movie/list?api_key=${TMDB_KEY}&language=en-US`
  );
  const genreById = Object.fromEntries(genreData.genres.map((g) => [g.id, g.name]));

  // 3. Fetch 3 pages (~60 movies) of free/ad-supported YouTube Movies (provider 235)
  const pages = await Promise.all(
    [1, 2, 3].map((page) =>
      fetchJson(
        `https://api.themoviedb.org/3/discover/movie?api_key=${TMDB_KEY}` +
          `&watch_region=${region}&with_watch_providers=235` +
          `&with_watch_monetization_types=free|ads&sort_by=popularity.desc&page=${page}`
      )
    )
  );

  const rawMovies = pages.flatMap((p) => p.results || []);
  const seen = new Set();
  const movies = [];

  for (const m of rawMovies) {
    if (!m.id || seen.has(m.id)) continue;
    seen.add(m.id);

    const year = m.release_date ? m.release_date.slice(0, 4) : "N/A";
    let videoId = ytMap[m.id] ?? null;

    if (videoId === null && newLookups < MAX_YT_LOOKUPS_PER_SYNC) {
      videoId = await lookupYoutubeVideoId(m.title, year);
      if (videoId) ytMap[m.id] = videoId;
      newLookups++;
    }

    const searchFallback = `https://www.youtube.com/results?search_query=${encodeURIComponent(
      `${m.title} ${year} full movie free`
    )}`;

    movies.push({
      id: String(m.id),
      title: m.title,
      year,
      rating: Number((m.vote_average || 0).toFixed(1)),
      voteCount: m.vote_count || 0,
      categories: (m.genre_ids || []).map((id) => genreById[id]).filter(Boolean),
      overview: m.overview || "No synopsis available.",
      posterUrl: m.poster_path ? `https://image.tmdb.org/t/p/w500${m.poster_path}` : null,
      backdropUrl: m.backdrop_path ? `https://image.tmdb.org/t/p/w780${m.backdrop_path}` : null,
      youtubeVideoId: videoId,
      watchUrl: videoId ? `https://www.youtube.com/watch?v=${videoId}` : searchFallback,
    });
  }

  const payload = {
    updatedAt: Date.now(),
    nextSyncAt: Date.now() + CACHE_TTL_MS,
    region,
    count: movies.length,
    movies,
  };

  // 4. Persist catalog cache and updated YouTube ID map
  await Promise.all([
    ddb.send(new PutCommand({ TableName: TABLE, Item: { pk: `CATALOG_${region}`, payload } })),
    ddb.send(new PutCommand({ TableName: TABLE, Item: { pk: "YT_VIDEO_MAP", map: ytMap } })),
  ]);

  return payload;
}

export const handler = async (event) => {
  const isScheduled = event.source === "aws.events";
  const region = event.queryStringParameters?.region || "US";
  const force = isScheduled || event.queryStringParameters?.force === "true";

  try {
    if (!force) {
      const cached = await ddb.send(
        new GetCommand({ TableName: TABLE, Key: { pk: `CATALOG_${region}` } })
      );
      const item = cached.Item?.payload;
      if (item && Date.now() - item.updatedAt < CACHE_TTL_MS) {
        return response(200, item);
      }
    }

    const fresh = await buildFreshCatalog(region);
    return isScheduled ? { status: "warmed", count: fresh.count } : response(200, fresh);
  } catch (err) {
    console.error("Lambda error:", err);
    return response(500, { error: "Failed to load movie catalog", detail: err.message });
  }
};

function response(statusCode, body) {
  return {
    statusCode,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Cache-Control": "public, max-age=3600",
    },
    body: JSON.stringify(body),
  };
}