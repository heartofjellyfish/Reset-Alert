// One FCM topic send fans out to subscribed iPhones. Device tokens stay with FCM.
let cachedToken;
function base64url(bytes) {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
const encode = value => base64url(new TextEncoder().encode(JSON.stringify(value)));

async function accessToken(credentials) {
  if (cachedToken && cachedToken.until > Date.now()) return cachedToken.value;
  const now = Math.floor(Date.now() / 1000);
  const endpoint = "https://oauth2.googleapis.com/token";
  const assertion = encode({alg:"RS256", typ:"JWT", kid:credentials.private_key_id}) + "." +
    encode({iss:credentials.client_email, scope:"https://www.googleapis.com/auth/firebase.messaging",
      aud:endpoint, iat:now, exp:now + 3600});
  const pem = credentials.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
    {name:"RSASSA-PKCS1-v1_5", hash:"SHA-256"}, false, ["sign"]);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(assertion));
  const res = await fetch(endpoint, {method:"POST", signal:AbortSignal.timeout(8000), body:new URLSearchParams({
    grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer", assertion:assertion + "." + base64url(new Uint8Array(signature))
  })});
  if (!res.ok) throw new Error("Google OAuth HTTP " + res.status);
  const data = await res.json();
  cachedToken = {value:data.access_token, until:Date.now() + (data.expires_in - 120) * 1000};
  return cachedToken.value;
}

export function messageFor(event, revision, topic, expires) {
  const source = event.provider === "Claude" ? "clauderesets.com" : "codex-reset.com";
  const parts = [];
  if (event.kind === "Banked reset" && event.expiresOn) parts.push("Use by " + event.expiresOn);
  if (event.start) parts.push("Expected " + event.start.replace("T"," ").replace(/(\.\d+)?Z$/, " UTC"));
  parts.push(event.summary.slice(0, 180));
  parts.push(source);
  return {
    topic,
    notification:{title:event.provider + " · " + (revision > 1 ? "Updated: " : "") + event.kind,
      body:parts.join(" · ")},
    data:{event_id:event.id, provider:event.provider, source:"https://" + source + "/"},
    apns:{headers:{"apns-push-type":"alert","apns-priority":"10",
      "apns-expiration":String(Math.floor(expires / 1000)),"apns-collapse-id":event.id.slice(-64)},
      payload:{aps:{sound:"default","thread-id":event.provider}}}
  };
}

export async function sendMessage(credentials, message, validateOnly = false) {
  const token = await accessToken(credentials);
  const url = "https://fcm.googleapis.com/v1/projects/" + credentials.project_id + "/messages:send";
  const res = await fetch(url, {method:"POST", signal:AbortSignal.timeout(10000),
    headers:{Authorization:"Bearer " + token,"Content-Type":"application/json"},
    body:JSON.stringify({message, validate_only:validateOnly})});
  if (!res.ok) {
    if (res.status === 401) cachedToken = undefined;
    const error = new Error("FCM HTTP " + res.status);
    const retry = res.headers.get("Retry-After");
    if (retry) error.retryAt = /^\d+$/.test(retry) ? Date.now() + Number(retry)*1000 : Date.parse(retry);
    throw error;
  }
  return (await res.json()).name;
}

export async function deliverPending(env) {
  if (!env.FCM_SERVICE_ACCOUNT) return;
  const db = env.DB, now = Date.now();
  const {results} = await db.prepare(`SELECT j.*, a.payload, (SELECT max(newer.revision) FROM push_jobs newer WHERE newer.event_id=j.event_id) AS latest_revision
    FROM push_jobs j JOIN announcements a ON a.id=j.event_id
    WHERE j.status='pending' AND j.available_at<=? ORDER BY j.created_at LIMIT 3`).bind(now).all();
  for (const job of results) {
    const lease = crypto.randomUUID();
    const claim = await db.prepare(`UPDATE push_jobs SET lease=?, available_at=?, attempts=attempts+1
      WHERE event_id=? AND revision=? AND status='pending' AND available_at<=?`)
      .bind(lease,now+120000,job.event_id,job.revision,now).run();
    if (!claim.meta.changes) continue;
    const event = JSON.parse(job.payload);
    const deadline = Date.parse(event.end ?? (event.expiresOn ? event.expiresOn + "T23:59:59-12:00" : ""));
    const expires = Math.min(job.created_at + 24*3600000, Number.isFinite(deadline) ? deadline : Infinity);
    let status = "skipped", result = null, next = 0;
    try {
      if (expires > now && job.revision === job.latest_revision) {
        result = await sendMessage(JSON.parse(env.FCM_SERVICE_ACCOUNT),
          messageFor(event, job.revision, event.provider.toLowerCase(), expires));
        status = "accepted";
      }
    } catch (error) {
      status = job.attempts >= 9 ? "failed" : "pending";
      result = String(error.message).slice(0,180);
      next = Math.max(Number.isFinite(error.retryAt) ? error.retryAt : 0,
        now + Math.min(60, 2 ** job.attempts) * 60000);
    }
    await db.prepare("UPDATE push_jobs SET status=?, result=?, available_at=?, lease=NULL WHERE event_id=? AND revision=? AND lease=?")
      .bind(status,result,next,job.event_id,job.revision,lease).run();
  }
}
