// SpeciSite Arvan Storage bridge
// Only the single administrator registered in public.site_admins can request uploads.
// S3 credentials remain in Supabase Edge Function Secrets.

import { createClient } from "@supabase/supabase-js";
import { S3Client, HeadBucketCommand, HeadObjectCommand, GetObjectCommand, PutObjectCommand } from "@aws-sdk/client-s3";
import { createPresignedPost } from "@aws-sdk/s3-presigned-post";
import { FetchHttpHandler } from "@smithy/fetch-http-handler";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const PUBLISHABLE_KEYS = (() => {
  try {
    return JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}") as Record<string, string>;
  } catch {
    return {} as Record<string, string>;
  }
})();
const SUPABASE_API_KEY =
  PUBLISHABLE_KEYS.default ??
  Deno.env.get("SUPABASE_ANON_KEY") ??
  "";

const S3_ENDPOINT = Deno.env.get("ARVAN_S3_ENDPOINT") ?? "https://s3.eu-west1.arvanstorage.ir";
const S3_REGION = Deno.env.get("ARVAN_S3_REGION") ?? "eu-west1";
const S3_BUCKET = Deno.env.get("ARVAN_S3_BUCKET") ?? "webs";
const S3_ACCESS_KEY_ID = Deno.env.get("ARVAN_S3_ACCESS_KEY_ID") ?? "";
const S3_SECRET_ACCESS_KEY = Deno.env.get("ARVAN_S3_SECRET_ACCESS_KEY") ?? "";

const MAX_FILE_SIZE = 25 * 1024 * 1024;
const PRESIGNED_POST_TTL_SECONDS = 300;

const DEFAULT_ALLOWED_ORIGINS = [
  "https://webs.s3-website.eu-west1.arvanstorage.ir",
  "https://qpmw.github.io",
  "http://localhost:3000"
];

const configuredOrigins =
  Deno.env.get("APP_ORIGINS") ??
  Deno.env.get("APP_ORIGIN") ??
  DEFAULT_ALLOWED_ORIGINS.join(",");

const ALLOWED_ORIGINS = Array.from(new Set([
  ...DEFAULT_ALLOWED_ORIGINS,
  ...configuredOrigins
    .split(",")
    .map((origin) => origin.trim().replace(/\/$/, ""))
    .filter((origin) => origin.length > 0 && origin !== "*")
]));

function corsHeaders(request: Request): HeadersInit {
  const origin = request.headers.get("origin");
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin"
  };

  if (origin && ALLOWED_ORIGINS.includes(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }

  return headers;
}

function json(request: Request, data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...corsHeaders(request),
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store"
    }
  });
}

function getS3Client(): S3Client {
  if (!S3_ACCESS_KEY_ID || !S3_SECRET_ACCESS_KEY) {
    throw new Error("ARVAN_CREDENTIALS_MISSING");
  }

  return new S3Client({
    region: S3_REGION,
    endpoint: S3_ENDPOINT,
    forcePathStyle: true,
    requestHandler: new FetchHttpHandler({ requestTimeout: 30000, keepAlive: false }),
    credentials: {
      accessKeyId: S3_ACCESS_KEY_ID,
      secretAccessKey: S3_SECRET_ACCESS_KEY
    },
    requestChecksumCalculation: "WHEN_REQUIRED",
    responseChecksumValidation: "WHEN_REQUIRED"
  });
}

function isSafeObjectKey(value: unknown): value is string {
  if (typeof value !== "string" || value.length < 1 || value.length > 512) {
    return false;
  }

  if (value.startsWith("/") || value.includes("\\") || value.includes("?") || value.includes("#")) {
    return false;
  }

  const segments = value.split("/");
  return segments.every((segment) =>
    segment.length > 0 &&
    segment !== "." &&
    segment !== ".." &&
    /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(segment)
  );
}

const ALLOWED_CONTENT_TYPES = new Set([
  "text/html",
  "text/css",
  "text/javascript",
  "application/javascript",
  "application/json",
  "application/manifest+json",
  "image/png",
  "image/jpeg",
  "image/webp",
  "image/gif",
  "image/svg+xml",
  "image/x-icon",
  "font/woff",
  "font/woff2",
  "application/font-woff",
  "application/wasm",
  "application/octet-stream"
]);

async function requireSiteAdmin(request: Request): Promise<{ userId: string; accessToken: string } | Response> {
  const authorization = request.headers.get("authorization") ?? "";
  const tokenMatch = authorization.match(/^Bearer\s+(.+)$/i);
  const accessToken = tokenMatch?.[1]?.trim();

  if (!accessToken) {
    return json(request, { error: "A signed-in user session is required." }, 401);
  }

  if (!SUPABASE_URL || !SUPABASE_API_KEY) {
    return json(request, { error: "Supabase function configuration is incomplete." }, 503);
  }

  const userClient = createClient(SUPABASE_URL, SUPABASE_API_KEY, {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
      detectSessionInUrl: false
    },
    global: {
      headers: { Authorization: `Bearer ${accessToken}` }
    }
  });

  const { data: userResult, error: userError } = await userClient.auth.getUser(accessToken);
  if (userError || !userResult.user) {
    return json(request, { error: "The user session is invalid or expired." }, 401);
  }

  const { data: adminRow, error: adminError } = await userClient
    .from("site_admins")
    .select("user_id")
    .eq("user_id", userResult.user.id)
    .maybeSingle();

  if (adminError) {
    console.error("Administrator lookup failed:", adminError.message);
    return json(request, { error: "Administrator authorization could not be verified." }, 503);
  }

  if (!adminRow) {
    return json(request, { error: "This operation is restricted to the SpeciSite administrator." }, 403);
  }

  return { userId: userResult.user.id, accessToken };
}

Deno.serve(async (request: Request): Promise<Response> => {
  const origin = request.headers.get("origin");
  if (origin && !ALLOWED_ORIGINS.includes(origin)) {
    return new Response(JSON.stringify({ error: "Origin is not allowed." }), {
      status: 403,
      headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" }
    });
  }

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(request) });
  }

  if (request.method !== "POST") {
    return json(request, { error: "Method not allowed. Use POST." }, 405);
  }

  const admin = await requireSiteAdmin(request);
  if (admin instanceof Response) return admin;

  const contentLengthHeader = request.headers.get("content-length");
  if (contentLengthHeader && Number(contentLengthHeader) > 4096) {
    return json(request, { error: "Request body is too large." }, 413);
  }

  let parsedBody: unknown;
  try {
    parsedBody = await request.json();
  } catch {
    return json(request, { error: "Request body must be valid JSON." }, 400);
  }

  if (
    parsedBody === null ||
    typeof parsedBody !== "object" ||
    Array.isArray(parsedBody)
  ) {
    return json(request, { error: "Request body must be a JSON object." }, 400);
  }

  const body = parsedBody as Record<string, unknown>;
  const action = body.action ?? "create-upload";

  let operationStage = "create-s3-client";
  try {
    const s3 = getS3Client();

    if (action === "health") {
      operationStage = "head-bucket";
      await s3.send(new HeadBucketCommand({ Bucket: S3_BUCKET }));
      return json(request, {
        ok: true,
        action: "health",
        bucket: S3_BUCKET,
        region: S3_REGION
      });
    }

    if (action === "deploy-loader") {
      const adminClient = createClient(SUPABASE_URL, SUPABASE_API_KEY, {
        auth: {
          autoRefreshToken: false,
          persistSession: false,
          detectSessionInUrl: false
        },
        global: {
          headers: { Authorization: `Bearer ${admin.accessToken}` }
        }
      });

      operationStage = "read-loader-from-supabase";
      const { data: loaderRow, error: loaderError } = await adminClient
        .from("site_pages")
        .select("html_content,version")
        .eq("slug", "system-arvan-bootstrap")
        .eq("is_published", false)
        .maybeSingle();

      if (loaderError) {
        console.error("Arvan loader source lookup failed:", loaderError.message);
        return json(request, { error: "The Arvan loader source could not be read from the page repository." }, 503);
      }

      if (!loaderRow || typeof loaderRow.html_content !== "string" ||
          !/^<!doctype html>/i.test(loaderRow.html_content) ||
          loaderRow.html_content.length > 64 * 1024) {
        return json(request, { error: "The private Arvan loader artifact is missing or invalid." }, 409);
      }

      const key = "index.html";
      const bodyBytes = new TextEncoder().encode(loaderRow.html_content);
      operationStage = "put-object-index-html";
      await s3.send(new PutObjectCommand({
        Bucket: S3_BUCKET,
        Key: key,
        Body: bodyBytes,
        ContentType: "text/html; charset=utf-8",
        CacheControl: "no-cache, max-age=0, must-revalidate"
      }));

      operationStage = "verify-head-object";
      const verified = await s3.send(new HeadObjectCommand({
        Bucket: S3_BUCKET,
        Key: key
      }));

      operationStage = "verify-get-object";
      const downloaded = await s3.send(new GetObjectCommand({
        Bucket: S3_BUCKET,
        Key: key
      }));

      if (!downloaded.Body) {
        return json(request, {
          error: "Arvan accepted the upload but returned an empty object body during verification.",
          expectedBytes: bodyBytes.byteLength,
          headContentLength: verified.ContentLength ?? null
        }, 502);
      }

      const downloadedBytes = await downloaded.Body.transformToByteArray();
      let contentMatches = downloadedBytes.byteLength === bodyBytes.byteLength;
      if (contentMatches) {
        for (let i = 0; i < bodyBytes.byteLength; i++) {
          if (downloadedBytes[i] !== bodyBytes[i]) {
            contentMatches = false;
            break;
          }
        }
      }

      if (!contentMatches) {
        return json(request, {
          error: "The uploaded object was retrieved, but its bytes do not match the Supabase loader source.",
          expectedBytes: bodyBytes.byteLength,
          downloadedBytes: downloadedBytes.byteLength,
          headContentLength: verified.ContentLength ?? null,
          etag: verified.ETag ?? null
        }, 502);
      }

      return json(request, {
        ok: true,
        action: "deploy-loader",
        bucket: S3_BUCKET,
        key,
        sourceSlug: "system-arvan-bootstrap",
        sourceVersion: loaderRow.version,
        sizeBytes: downloadedBytes.byteLength,
        headContentLength: verified.ContentLength ?? null,
        etag: verified.ETag ?? null,
        verification: "get-object-byte-for-byte-match",
        publicUrl: "https://webs.s3-website.eu-west1.arvanstorage.ir/",
        objectUrl: "https://webs.s3-website.eu-west1.arvanstorage.ir/index.html"
      });
    }

    if (action !== "create-upload") {
      return json(request, { error: "Unknown action." }, 400);
    }

    // Respect the central platform upload switch before issuing a presigned URL.
    // health and deploy-loader remain available for diagnostics and platform operations.
    operationStage = "check-upload-feature-flag";
    const uploadSettingsClient = createClient(SUPABASE_URL, SUPABASE_API_KEY, {
      auth: {
        autoRefreshToken: false,
        persistSession: false,
        detectSessionInUrl: false
      },
      global: {
        headers: { Authorization: `Bearer ${admin.accessToken}` }
      }
    });
    const { data: platformSettings, error: settingsError } = await uploadSettingsClient
      .from("platform_settings")
      .select("uploads_enabled")
      .eq("singleton", true)
      .maybeSingle();

    if (settingsError) {
      console.error("Platform upload setting lookup failed:", settingsError.message);
      return json(request, { error: "The platform upload setting could not be verified." }, 503);
    }

    if (platformSettings?.uploads_enabled !== true) {
      return json(request, { error: "File uploads are currently disabled by the SpeciSite administrator." }, 403);
    }

    const suppliedKey = body.key;
    const fileName = body.fileName;
    const contentType = typeof body.contentType === "string" && body.contentType.trim().length > 0
      ? body.contentType.trim()
      : "application/octet-stream";
    const size = body.size;

    let key: string;
    if (suppliedKey !== undefined) {
      if (!isSafeObjectKey(suppliedKey)) {
        return json(request, { error: "The object key is invalid." }, 400);
      }
      key = suppliedKey;
    } else {
      if (typeof fileName !== "string" || fileName.trim().length === 0 || fileName.length > 512) {
        return json(request, { error: "Provide either a valid object key or fileName." }, 400);
      }
      const safeName = fileName
        .normalize("NFKC")
        .replace(/[^A-Za-z0-9._-]/g, "_")
        .replace(/^\\.+/, "")
        .slice(-100) || "upload.bin";
      key = `assets/${admin.userId}/${crypto.randomUUID()}-${safeName}`;
    }

    if (!ALLOWED_CONTENT_TYPES.has(contentType)) {
      return json(request, { error: "This file content type is not allowed." }, 415);
    }

    if (!Number.isSafeInteger(size) || Number(size) < 1 || Number(size) > MAX_FILE_SIZE) {
      return json(request, {
        error: `File size must be between 1 byte and ${MAX_FILE_SIZE} bytes.`
      }, 413);
    }

    const post = await createPresignedPost(s3, {
      Bucket: S3_BUCKET,
      Key: key,
      Expires: PRESIGNED_POST_TTL_SECONDS,
      Fields: { "Content-Type": contentType },
      Conditions: [
        ["content-length-range", Number(size), Number(size)],
        ["eq", "$Content-Type", contentType]
      ]
    });

    return json(request, {
      ok: true,
      action: "create-upload",
      uploadMethod: "POST",
      key,
      objectKey: key,
      url: post.url,
      uploadUrl: post.url,
      fields: post.fields,
      bucket: S3_BUCKET,
      contentType,
      expiresIn: PRESIGNED_POST_TTL_SECONDS,
      expiresInSeconds: PRESIGNED_POST_TTL_SECONDS,
      maxFileSize: MAX_FILE_SIZE
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    const errorName = error instanceof Error ? error.name : "UnknownError";
    const awsError = error as { code?: string; Code?: string; $metadata?: { httpStatusCode?: number; requestId?: string } };
    console.error("Arvan storage bridge error:", `${operationStage}: ${errorName}: ${message}`, { code: awsError?.code ?? awsError?.Code ?? null, httpStatusCode: awsError?.$metadata?.httpStatusCode ?? null, requestId: awsError?.$metadata?.requestId ?? null });

    if (message === "ARVAN_CREDENTIALS_MISSING") {
      return json(request, {
        error: "Arvan S3 credentials are not configured in Supabase Edge Function Secrets."
      }, 503);
    }

    return json(request, {
      error: "Arvan S3 operation failed.",
      stage: operationStage,
      cause: `${errorName}: ${message}`,
      s3HttpStatus: awsError?.$metadata?.httpStatusCode ?? null,
      s3Code: awsError?.code ?? awsError?.Code ?? null
    }, 502);
  }
});
