// Edge Function: Face Verification via AWS Rekognition
// Deploy: supabase functions deploy face-verify
// Required env (fail closed if missing):
//   SUPABASE_URL, SUPABASE_ANON_KEY        (auto-injected by Supabase)
//   AWS_REGION, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, FACE_COLLECTION_ID
// Optional env:
//   AWS_SESSION_TOKEN                      (temporary credentials)
//   ALLOWED_ORIGINS                        (comma-separated CORS allowlist;
//                                           unset = no browser origin allowed,
//                                           native apps send no Origin)
// Request (Authorization: Bearer <user JWT> required):
//   { "faceImageBase64": "<jpeg/png base64>", "action": "verify" | "enroll" }
//   Legacy clients that sent userId get "verify", without it "enroll";
//   userId/collectionId values from the client are always ignored --
//   identity comes from the JWT and the collection from env only.

import { createClient } from "jsr:@supabase/supabase-js@2";

const MAX_IMAGE_BYTES = 5 * 1024 * 1024; // Rekognition Bytes limit
const MAX_BODY_CHARS = 7_200_000; // base64 of 5 MiB + JSON overhead
const MATCH_THRESHOLD = 90;

const allowedOrigins = (Deno.env.get("ALLOWED_ORIGINS") ?? "")
  .split(",").map((o) => o.trim()).filter(Boolean);

function corsHeaders(req: Request): Record<string, string> | null {
  const origin = req.headers.get("Origin");
  if (!origin) return {}; // native app / server caller: no CORS needed
  if (!allowedOrigins.includes(origin)) return null;
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization, apikey, x-client-info",
    "Vary": "Origin",
  };
}

function json(req: Request, status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...(corsHeaders(req) ?? {}) },
  });
}

// ---- AWS Signature Version 4 ----
const encoder = new TextEncoder();

async function sha256Hex(data: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(data));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function hmac(key: ArrayBuffer | Uint8Array, data: string): Promise<ArrayBuffer> {
  const cryptoKey = await crypto.subtle.importKey(
    "raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  return crypto.subtle.sign("HMAC", cryptoKey, encoder.encode(data));
}

async function rekognition(
  operation: "SearchFacesByImage" | "IndexFaces",
  payload: Record<string, unknown>,
): Promise<{ ok: boolean; status: number; data: Record<string, unknown> }> {
  const region = Deno.env.get("AWS_REGION");
  const accessKey = Deno.env.get("AWS_ACCESS_KEY_ID");
  const secretKey = Deno.env.get("AWS_SECRET_ACCESS_KEY");
  const sessionToken = Deno.env.get("AWS_SESSION_TOKEN");
  // Region comes from env, but validate its shape anyway: it becomes
  // part of the request host, so anything else is a config error.
  if (!region || !/^[a-z]{2}(-gov)?-[a-z]+-\d$/.test(region) ||
      !accessKey || !secretKey) {
    throw new Error("aws_not_configured");
  }

  const host = `rekognition.${region}.amazonaws.com`;
  const body = JSON.stringify(payload);
  const now = new Date();
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
  const dateStamp = amzDate.slice(0, 8);
  const target = `RekognitionService.${operation}`;

  const headers: Record<string, string> = {
    "content-type": "application/x-amz-json-1.1",
    "host": host,
    "x-amz-date": amzDate,
    "x-amz-target": target,
  };
  if (sessionToken) headers["x-amz-security-token"] = sessionToken;
  const signedHeaderNames = Object.keys(headers).sort();
  const canonicalHeaders = signedHeaderNames.map((h) => `${h}:${headers[h].trim()}\n`).join("");
  const signedHeaders = signedHeaderNames.join(";");

  const canonicalRequest = [
    "POST", "/", "", canonicalHeaders, signedHeaders, await sha256Hex(body),
  ].join("\n");
  const scope = `${dateStamp}/${region}/rekognition/aws4_request`;
  const stringToSign = [
    "AWS4-HMAC-SHA256", amzDate, scope, await sha256Hex(canonicalRequest),
  ].join("\n");

  let signingKey = await hmac(encoder.encode(`AWS4${secretKey}`), dateStamp);
  signingKey = await hmac(signingKey, region);
  signingKey = await hmac(signingKey, "rekognition");
  signingKey = await hmac(signingKey, "aws4_request");
  const signatureBytes = await hmac(signingKey, stringToSign);
  const signature = [...new Uint8Array(signatureBytes)]
    .map((b) => b.toString(16).padStart(2, "0")).join("");

  const resp = await fetch(`https://${host}/`, {
    method: "POST",
    headers: {
      "Content-Type": headers["content-type"],
      "X-Amz-Date": amzDate,
      "X-Amz-Target": target,
      ...(sessionToken ? { "X-Amz-Security-Token": sessionToken } : {}),
      "Authorization":
        `AWS4-HMAC-SHA256 Credential=${accessKey}/${scope}, ` +
        `SignedHeaders=${signedHeaders}, Signature=${signature}`,
    },
    body,
    signal: AbortSignal.timeout(15_000),
  });

  let data: Record<string, unknown> = {};
  try {
    data = await resp.json();
  } catch { /* non-JSON error body: treated as generic failure below */ }
  return { ok: resp.ok, status: resp.status, data };
}

// ---- Image validation: size, base64 shape, JPEG/PNG magic bytes ----
function validateImage(input: unknown): string | null {
  if (typeof input !== "string" || input.length === 0) return null;
  let base64 = input.trim();
  const dataUrl = base64.match(/^data:image\/(jpeg|png);base64,(.+)$/s);
  if (dataUrl) base64 = dataUrl[2];
  if (base64.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(base64)) return null;
  let bytes: Uint8Array;
  try {
    const binary = atob(base64);
    bytes = Uint8Array.from(binary, (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
  if (bytes.length < 1024 || bytes.length > MAX_IMAGE_BYTES) return null;
  const isJpeg = bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  const isPng = bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
  if (!isJpeg && !isPng) return null;
  return base64;
}

// Best-effort per-user rate limit. Edge isolates are ephemeral and
// parallel, so this only blunts bursts from one account; the real
// control is AWS budget alarms / Supabase function limits (owner step).
const RATE_LIMIT = 10; // requests per user per hour per isolate
const rateBuckets = new Map<string, number[]>();
function rateLimited(userId: string): boolean {
  const now = Date.now();
  const hits = (rateBuckets.get(userId) ?? []).filter((t) => now - t < 3_600_000);
  if (hits.length >= RATE_LIMIT) {
    rateBuckets.set(userId, hits);
    return true;
  }
  hits.push(now);
  rateBuckets.set(userId, hits);
  if (rateBuckets.size > 10_000) rateBuckets.clear();
  return false;
}

Deno.serve(async (req) => {
  if (corsHeaders(req) === null) {
    return new Response(JSON.stringify({ error: "Origin not allowed" }), {
      status: 403, headers: { "Content-Type": "application/json" },
    });
  }
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(req) ?? {} });
  }
  if (req.method !== "POST") {
    return json(req, 405, { error: "Method not allowed" });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const collectionId = Deno.env.get("FACE_COLLECTION_ID");
    if (!supabaseUrl || !supabaseAnonKey || !collectionId ||
        !Deno.env.get("AWS_ACCESS_KEY_ID") || !Deno.env.get("AWS_SECRET_ACCESS_KEY") ||
        !Deno.env.get("AWS_REGION")) {
      console.error("face-verify: missing required env configuration");
      return json(req, 503, { error: "Face verification is not available" });
    }

    // Authenticate: identity comes from the JWT, never the body.
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.match(/^Bearer\s+(.+)$/i)?.[1];
    if (!token) return json(req, 401, { error: "Authentication required" });

    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    });
    const { data: userData, error: userError } = await supabase.auth.getUser(token);
    if (userError || !userData.user) {
      return json(req, 401, { error: "Authentication required" });
    }
    const userId = userData.user.id;

    // Account must exist and not be suspended (RLS: own profile only).
    const { data: profile } = await supabase
      .from("profiles").select("account_status").eq("id", userId).maybeSingle();
    if (!profile) return json(req, 403, { error: "Profile not found" });
    if (profile.account_status !== "active") {
      return json(req, 403, { error: "Account is not active" });
    }
    if (rateLimited(userId)) {
      return json(req, 429, { error: "Too many attempts. Try again later." });
    }

    if (!(req.headers.get("Content-Type") ?? "").includes("application/json")) {
      return json(req, 415, { error: "Expected application/json" });
    }
    const declared = Number(req.headers.get("Content-Length") ?? "0");
    if (declared > MAX_BODY_CHARS) {
      return json(req, 413, { error: "Image too large" });
    }
    // Stream with a hard cap so a chunked/lying client cannot make the
    // function buffer an unbounded body in memory.
    const chunks: Uint8Array[] = [];
    let total = 0;
    if (req.body) {
      for await (const chunk of req.body) {
        total += chunk.length;
        if (total > MAX_BODY_CHARS) {
          return json(req, 413, { error: "Image too large" });
        }
        chunks.push(chunk);
      }
    }
    const joined = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      joined.set(chunk, offset);
      offset += chunk.length;
    }
    const rawBody = new TextDecoder().decode(joined);
    let body: Record<string, unknown>;
    try {
      body = JSON.parse(rawBody);
    } catch {
      return json(req, 400, { error: "Invalid request body" });
    }

    // userId / collectionId in the body are deliberately ignored.
    const action = body.action === "enroll" || body.action === "verify"
      ? body.action
      : ("userId" in body ? "verify" : "enroll");
    const imageBase64 = validateImage(body.faceImageBase64);
    if (!imageBase64) {
      return json(req, 400, { error: "faceImageBase64 must be a JPEG or PNG image up to 5 MB" });
    }

    const search = await rekognition("SearchFacesByImage", {
      CollectionId: collectionId,
      Image: { Bytes: imageBase64 },
      FaceMatchThreshold: MATCH_THRESHOLD,
      MaxFaces: 5,
    });
    if (!search.ok) {
      const type = String(search.data.__type ?? "");
      if (type.includes("InvalidParameterException")) {
        return json(req, 422, { error: "No face detected in image" });
      }
      console.error(`face-verify: Rekognition search failed, status ${search.status}`);
      return json(req, 502, { error: "Face verification is not available" });
    }
    const matches = (search.data.FaceMatches ?? []) as Array<{
      Similarity?: number;
      Face?: { ExternalImageId?: string };
    }>;
    const ownMatch = matches.find((m) => m.Face?.ExternalImageId === userId);
    const otherMatch = matches.find((m) => m.Face?.ExternalImageId &&
      m.Face.ExternalImageId !== userId);

    if (action === "verify") {
      return json(req, 200, {
        success: true,
        verified: Boolean(ownMatch),
        ...(ownMatch?.Similarity ? { similarity: Math.round(ownMatch.Similarity) } : {}),
      });
    }

    // Enroll: refuse to bind a face already enrolled to another account.
    if (otherMatch) {
      return json(req, 409, { error: "This face is already enrolled to another account" });
    }
    if (ownMatch) {
      return json(req, 200, { success: true, enrolled: true, alreadyEnrolled: true });
    }
    const indexed = await rekognition("IndexFaces", {
      CollectionId: collectionId,
      Image: { Bytes: imageBase64 },
      ExternalImageId: userId,
      DetectionAttributes: [],
      MaxFaces: 1,
      QualityFilter: "AUTO",
    });
    if (!indexed.ok) {
      const type = String(indexed.data.__type ?? "");
      if (type.includes("InvalidParameterException")) {
        return json(req, 422, { error: "No face detected in image" });
      }
      console.error(`face-verify: Rekognition index failed, status ${indexed.status}`);
      return json(req, 502, { error: "Face verification is not available" });
    }
    const records = (indexed.data.FaceRecords ?? []) as unknown[];
    if (records.length !== 1) {
      return json(req, 422, { error: "No usable face detected in image" });
    }
    return json(req, 200, { success: true, enrolled: true });
  } catch (err) {
    // Never leak raw error details to clients.
    console.error("face-verify: unexpected failure",
      err instanceof Error ? err.name : "unknown");
    return json(req, 500, { error: "Face verification is not available" });
  }
});
