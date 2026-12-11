import { deliverPending } from "./push.js";

const sources = {
  Codex: "https://codex-reset.com/",
  Claude: "https://clauderesets.com/",
};
const userAgent = "ResetAlerts/0.1 (+https://github.com/heartofjellyfish/Reset-Alert)";
const minute = 60_000;

async function readJSON(url) {
  const response = await fetch(url, {
    headers: { Accept: "application/json", "User-Agent": userAgent },
    signal: AbortSignal.timeout(12_000),
  });
  if (!response.ok) {
    const error = new Error("upstream HTTP " + response.status);
    const retry = response.headers.get("Retry-After");
    if (retry) {
      error.retryAfter = /^\d+$/.test(retry) ? Date.now() + Number(retry) * 1000 : Date.parse(retry);
    }
    throw error;
  }
  return response.json();
}

function event(provider, row, kind, details = {}) {
  if (!row.id || typeof row.summary !== "string") throw new Error("Incomplete upstream record");
  return {
    id: provider.toLowerCase() + "-" + row.id,
    provider, kind,
    announced: row.announced_at ?? row.announced_on ?? row.source_at ?? "",
    summary: row.summary, ...details,
  };
}

function timeStamp(value) {
  const millis = typeof value === "string" && value.includes("T") ? Date.parse(value) : NaN;
  return Number.isFinite(millis) ? new Date(millis).toISOString() : null;
}

function xPostID(url) {
  try {
    const link = new URL(url);
    if (link.protocol === "https:" && ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].includes(link.hostname)) {
      return /^\/[^/]+\/status\/(\d+)\/?$/.exec(link.pathname)?.[1];
    }
  } catch { /* Older upstream rows may have no post URL. */ }
}

function codexPost(url, feed, postedAt) {
  const id = xPostID(url);
  if (!id) return undefined;
  const tweet = feed?.tweets?.find(post => String(post.id) === id);
  const handle = new URL(url).pathname.split("/")[1];
  const displayName = feed?.profile?.handle?.toLowerCase() === handle.toLowerCase() ? feed.profile.name : undefined;
  return {
    url, handle, author: displayName,
    postedAt: timeStamp(tweet?.at) ?? timeStamp(postedAt) ?? undefined,
    text: typeof tweet?.text === "string" && tweet.text.trim() ? tweet.text : undefined,
  };
}

export function codexSnapshot(forecast, history, feed) {
  if (!Object.hasOwn(forecast, "last_reset_at") || !Array.isArray(history.events)) throw new Error("Unexpected Codex schema");
  if (!Number.isFinite(Date.parse(forecast.updated_at)) || Date.now() - Date.parse(forecast.updated_at) > 10 * minute) {
    throw new Error("Codex published copy is stale");
  }
  const lastAt = timeStamp(forecast.last_reset_at);
  const alert = forecast.latest_alert;
  const confirmation = lastAt && alert?.kind === "reset" && alert.state === "confirmed" &&
    (timeStamp(alert.observed_at) ?? timeStamp(alert.source_at)) === lastAt ? alert : null;

  let lastEvent;
  const events = new Map();
  for (const row of history.events) {
    if (!row.banked_grant && !(row.group === "reset" && row.announcement_state === "announced" && row.confirmed !== false)) continue;
    const window = row.official_window;
    const matchesLast = !row.banked_grant && lastAt &&
      [row.observed_at, row.effective_at, row.announced_at].some(stamp => timeStamp(stamp) === lastAt);
    const scheduled = !matchesLast && (window?.target_at || window?.end_at || window?.start_at ||
      (Number.isFinite(Date.parse(row.effective_at)) && Date.parse(row.effective_at) > Date.parse(row.announced_at)));
    const kind = row.banked_grant ? "Banked reset" : scheduled ? "Auto reset" : "Reset applied";
    const evidenceURL = matchesLast && confirmation?.confirmation_url ? confirmation.confirmation_url : row.url;
    const item = event("Codex", row, kind, {
      source: row.url,
      post: codexPost(evidenceURL, feed, matchesLast ? confirmation?.confirmed_at : undefined),
      ...(kind === "Auto reset" && {
        start: window?.target_at ?? window?.start_at ?? row.effective_at,
        end: window?.end_at ?? window?.target_at ?? row.effective_at,
      }),
    });
    if (matchesLast && (!lastEvent || row.id === confirmation?.id)) lastEvent = item;
    events.set(item.id, item);
  }

  if (alert?.kind === "watch" && alert.state === "active" && !events.has("codex-" + alert.id)) {
    const item = event("Codex", alert, "Reset watch", {source: alert.url,
      post: codexPost(alert.url, feed, alert.source_at), start: alert.window?.start_at, end: alert.window?.end_at});
    events.set(item.id, item);
  }
  const lastReset = lastAt ? {
    at: lastAt, basis: confirmation?.confirmation_source === "operator_observed" ? "observed" : "verified",
    scope: "global", eventID: lastEvent?.id, confirmedByPost: !!xPostID(confirmation?.confirmation_url),
    post: lastEvent?.post ?? codexPost(confirmation?.confirmation_url, feed, confirmation?.confirmed_at),
    source: lastEvent?.source ?? confirmation?.confirmation_url,
  } : null;
  return {events: [...events.values()], lastReset};
}

let postFeedRetryAt = 0;
async function codexFeed() {
  const [forecast, history, feed] = await Promise.all([
    readJSON(sources.Codex + "api/forecast"),
    readJSON(sources.Codex + "api/timeline"),
    Date.now() >= postFeedRetryAt ? readJSON(sources.Codex + "api/feed").catch(error => {
      if (Number.isFinite(error.retryAfter)) postFeedRetryAt = error.retryAfter;
      console.warn("Codex source posts", error.message);
      return undefined;
    }) : undefined,
  ]);
  return codexSnapshot(forecast, history, feed);
}

export function claudeSnapshot(data) {
  if (!Array.isArray(data?.reset_offers) || !Object.hasOwn(data, "latest_reset")) throw new Error("Unexpected Claude schema");
  const events = new Map();
  const add = (row, kind) => {
    if (!row || ["cancelled", "retracted"].includes(row.event_status)) return;
    const original = row.sources?.find(s => s.role === "original") ?? row.sources?.[0];
    const item = event("Claude", row, kind, {
      source: original?.url ?? row.url, audience: row.audience?.statement,
      post: original?.url && {
        url: original.url, handle: original.handle, author: original.display_name,
        postedAt: original.posted_at, text: original.excerpt, isExcerpt: true,
      },
      expiresOn: row.reset_offer?.expires_on, start: kind === "Auto reset" ? row.effective_at : undefined,
    });
    events.set(item.id, item);
    return item;
  };
  const applied = data.latest_reset?.event_status === "confirmed" && data.latest_reset.kind === "usage_reset"
    ? add(data.latest_reset, "Reset applied") : null;
  add(data.announced_reset, "Auto reset");
  for (const row of data.reset_offers) add(row, "Banked reset");
  const effectiveAt = timeStamp(data.latest_reset?.effective_at);
  const at = effectiveAt ?? applied?.announced;
  const lastReset = applied && at ? {
    at, basis: effectiveAt ? "verified" : "reported", audience: applied.audience,
    eventID: applied.id, post: applied.post, source: applied.source,
  } : null;
  return {events: [...events.values()], lastReset};
}

async function claudeFeed() {
  const {data} = await readJSON(sources.Claude + "api/v1/status");
  return claudeSnapshot(data);
}

// The rolling original-post feed can temporarily omit older posts. Preserve a
// verified copy only when it belongs to the exact same permalink.
function keepEvidence(current, previous) {
  if (current?.url && current.url === previous?.url && !current.text && previous.text) {
    return {...current, author: current.author ?? previous.author,
      postedAt: current.postedAt ?? previous.postedAt, text: previous.text, isExcerpt: previous.isExcerpt};
  }
  return current;
}

async function syncProvider(db, provider, time) {
  // Acquire a per-minute lease; delayed invocations cannot overwrite newer results.
  const lease = await db.prepare("UPDATE feeds SET attempt = ? WHERE provider = ? AND attempt < ? AND retry_after <= ?")
    .bind(time, provider, time, time).run();
  if (!lease.meta.changes) return;
  try {
    const {events, lastReset} = provider === "Codex" ? await codexFeed() : await claudeFeed();
    const previous = await db.prepare("SELECT events, last_reset FROM feeds WHERE provider = ?").bind(provider).first();
    const oldEvents = new Map(JSON.parse(previous?.events ?? "[]").map(item => [item.id, item]));
    for (const item of events) item.post = keepEvidence(item.post, oldEvents.get(item.id)?.post);
    if (lastReset) {
      const oldReset = JSON.parse(previous?.last_reset ?? "null");
      if (oldReset?.at === lastReset.at) {
        if (oldReset.confirmedByPost && !lastReset.confirmedByPost) {
          lastReset.confirmedByPost = true;
          lastReset.basis = oldReset.basis;
          lastReset.post = oldReset.post;
        } else {
          lastReset.post = keepEvidence(lastReset.post, oldReset.post);
        }
      }
      const resetEvent = events.find(event => event.id === lastReset.eventID);
      if (resetEvent && lastReset.post) resetEvent.post = lastReset.post;
    }
    const payload = JSON.stringify(events.sort((a, b) => b.announced.localeCompare(a.announced)));
    await db.batch([db.prepare("UPDATE feeds SET checked = ?, state = 'ok', events = ?, last_reset = ?, retry_after = 0, last_error = NULL WHERE provider = ? AND attempt = ?")
      .bind(Date.now(), payload, lastReset ? JSON.stringify(lastReset) : null, provider, time),
      db.prepare("INSERT OR IGNORE INTO push_ready(provider) SELECT provider FROM feeds WHERE provider = ? AND checked IS NOT NULL").bind(provider)]);
  } catch (error) {
    const retry = Number.isFinite(error.retryAfter) ? error.retryAfter : 0;
    await db.prepare("UPDATE feeds SET state = 'delayed', retry_after = ?, last_error = ? WHERE provider = ? AND attempt = ?")
      .bind(retry, String(error.message).slice(0, 180), provider, time).run();
    console.error(provider, error.message);
  }
}

export default {
  async scheduled(controller, env) {
    const time = Math.floor(controller.scheduledTime / minute) * minute;
    await Promise.all(Object.keys(sources).map(p => syncProvider(env.DB, p, time)));
    await deliverPending(env);
  },
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (request.method !== "GET") return new Response(null, {status: 405, headers: {Allow: "GET"}});
    if (path !== "/v1/overview" && !path.startsWith("/v1/events/")) return new Response(null, {status: 404});
    if (path.startsWith("/v1/events/")) {
      const id = path.slice("/v1/events/".length);
      const row = await env.DB.prepare("SELECT provider, payload, revision FROM announcements WHERE id = ?").bind(id).first();
      if (!row) return new Response(null, {status: 404});
      return Response.json({event: JSON.parse(row.payload), source: sources[row.provider], revision: row.revision});
    }
    const readFeeds = () => env.DB.prepare("SELECT provider, attempt, checked, state, events, last_reset FROM feeds ORDER BY provider").all();
    let {results} = await readFeeds();
    // Bootstrap an empty database while the first Cloudflare cron trigger propagates.
    const empty = results.filter(row => row.attempt === 0);
    if (empty.length) {
      const time = Math.floor(Date.now() / minute) * minute;
      await Promise.all(empty.map(row => syncProvider(env.DB, row.provider, time)));
      ({results} = await readFeeds());
    }
    const providers = results.map(row => ({
      provider: row.provider, source: sources[row.provider],
      checked: row.checked ? new Date(row.checked).toISOString() : null,
      state: row.checked && Date.now() - row.checked > 4 * minute ? "delayed" : row.state,
      events: JSON.parse(row.events), lastReset: JSON.parse(row.last_reset ?? "null"),
    }));
    return Response.json({providers}, {headers: {"Cache-Control":"public, max-age=30"}});
  },
};
