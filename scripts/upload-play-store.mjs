#!/usr/bin/env node
// Uploads a signed .aab to Google Play and puts it on one or more tracks, through the Play
// Developer API (v3) with a service account. Plain Node: the OAuth token is a JWT signed with
// node:crypto, the calls are fetch.
//
// Usage: upload-play-store.mjs <aab> [track[,track...]]
//
// Environment (empty counts as unset):
//   AAB_PATH                   the .aab, when not given as the first argument
//   PLAY_STORE_TRACK           internal (default), alpha, beta, production, ... A comma list puts
//                              the one upload on each track, in the same edit.
//   ANDROID_PACKAGE_NAME       defaults to ATLAS_APP_ID, then dev.sejder.atlastodo
//   PLAY_STORE_RELEASE_STATUS  completed (default), inProgress, halted or draft. `completed` rolls
//                              out to everyone on the track at once; for a staged rollout use
//                              inProgress with PLAY_STORE_USER_FRACTION.
//   PLAY_STORE_USER_FRACTION   share of users (0-1, exclusive) for inProgress / halted
//   PLAY_STORE_RELEASE_NAME    defaults to "<version> (<versionCode>)", from apps/flutter/pubspec.yaml
//   RELEASE_NOTES              en-US release notes text; else
//   RELEASE_NOTES_FILE         a RELEASE_NOTES.md, whose "## v<version>" section becomes Play's
//                              plain text (at most 500 characters, with a link to RELEASE_URL)
//   RELEASE_URL                the full notes, linked when the section is cut short
//   GOOGLE_PLAY_SERVICE_ACCOUNT_JSON  the service account's JSON key (or a path to it); else
//   GOOGLE_APPLICATION_CREDENTIALS    a path to it
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

// Play's "What's new" from a RELEASE_NOTES.md section: plain lines, at most 500 characters.
function playNotes(markdown, version, url = "") {
  const lines = [];
  let found = false;
  for (const raw of markdown.split("\n")) {
    const line = raw.trimEnd();
    if (line === `## v${version}`) {
      found = true;
      continue;
    }
    if (!found) continue;
    if (line.startsWith("## ")) break;
    if (!line.trim()) continue;
    const text = line
      .replace(/^#+\s*/, "")
      .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
      .replace(/[*_`]/g, "");
    lines.push(text.startsWith("- ") ? `• ${text.slice(2)}` : text);
  }
  if (!found) return "";
  const max = 500;
  const all = lines.join("\n");
  if (all.length <= max) return all;
  const more = url ? `\n… ${url}` : "\n…";
  let out = "";
  for (const l of lines) {
    if ((out ? out.length + 1 : 0) + l.length + more.length > max) break;
    out += (out ? "\n" : "") + l;
  }
  return out + more;
}

const API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";
const UPLOAD = "https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications";
const SCOPE = "https://www.googleapis.com/auth/androidpublisher";

async function accessToken(sa) {
  const b64 = (v) => Buffer.from(typeof v === "string" ? v : JSON.stringify(v)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${b64({ alg: "RS256", typ: "JWT" })}.${b64({
    iss: sa.client_email,
    scope: SCOPE,
    aud: sa.token_uri || "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })}`;
  const signature = crypto.sign("RSA-SHA256", Buffer.from(unsigned), sa.private_key).toString("base64url");
  const res = await fetch(sa.token_uri || "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${signature}`,
    }),
  });
  const body = await res.json();
  if (!res.ok) throw new Error(`token request failed: ${res.status} ${JSON.stringify(body)}`);
  return body.access_token;
}

function api(token) {
  return async (method, url, body, headers = {}) => {
    const res = await fetch(url, {
      method,
      headers: { authorization: `Bearer ${token}`, ...(body && !(body instanceof Uint8Array) ? { "content-type": "application/json" } : {}), ...headers },
      body: body === undefined ? undefined : body instanceof Uint8Array ? body : JSON.stringify(body),
    });
    const text = await res.text();
    const data = text ? JSON.parse(text) : {};
    if (!res.ok) throw new Error(`${method} ${url}: ${res.status} ${text}`);
    return data;
  };
}

const STATUSES = ["completed", "inProgress", "halted", "draft"];

async function main() {
  // The version and versionCode the AAB was built with: pubspec.yaml's `version: X.Y.Z+CODE`.
  const pubspec = fs.readFileSync(path.join(import.meta.dirname, "..", "apps/flutter/pubspec.yaml"), "utf8");
  const [, appVersion, appVersionCode] = pubspec.match(/^version: ([^+\n]+)\+(\d+)$/m) ?? [];
  const aabPath = process.argv[2] || process.env.AAB_PATH;
  const tracks = [
    ...new Set(
      (process.argv[3] || process.env.PLAY_STORE_TRACK || "internal")
        .split(",")
        .map((t) => t.trim())
        .filter(Boolean),
    ),
  ];
  const packageName =
    process.env.ANDROID_PACKAGE_NAME || process.env.ATLAS_APP_ID || "dev.sejder.atlastodo";
  const notesFile = process.env.RELEASE_NOTES_FILE;
  const releaseNotes =
    process.env.RELEASE_NOTES ||
    (notesFile && fs.existsSync(notesFile)
      ? playNotes(fs.readFileSync(notesFile, "utf8"), appVersion, process.env.RELEASE_URL)
      : "") ||
    "Automated CI release";
  const status = process.env.PLAY_STORE_RELEASE_STATUS || "completed";
  const fractionRaw = process.env.PLAY_STORE_USER_FRACTION;
  const userFraction = fractionRaw ? Number(fractionRaw) : undefined;

  if (!STATUSES.includes(status)) {
    console.error(
      `❌ Error: PLAY_STORE_RELEASE_STATUS must be one of ${STATUSES.join(", ")} (got "${status}").`,
    );
    process.exit(1);
  }
  // Play requires a fraction for a staged (inProgress/halted) release and rejects it otherwise.
  const staged = status === "inProgress" || status === "halted";
  if (
    staged !== (userFraction !== undefined) ||
    (staged && !(userFraction > 0 && userFraction < 1))
  ) {
    console.error(
      `❌ Error: PLAY_STORE_USER_FRACTION (between 0 and 1) is required with status inProgress/halted, and only then.`,
    );
    process.exit(1);
  }

  if (!aabPath || !fs.existsSync(aabPath)) {
    console.error(`❌ Error: AAB file not found at: ${aabPath}`);
    process.exit(1);
  }

  const saJsonEnv = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
  const saKeyFileEnv = process.env.GOOGLE_APPLICATION_CREDENTIALS;

  let credentials;
  if (saJsonEnv) {
    credentials = JSON.parse(fs.existsSync(saJsonEnv) ? fs.readFileSync(saJsonEnv, "utf8") : saJsonEnv);
  } else if (saKeyFileEnv && fs.existsSync(saKeyFileEnv)) {
    credentials = JSON.parse(fs.readFileSync(saKeyFileEnv, "utf8"));
  } else {
    console.error(
      "❌ Error: No Google Play Service Account JSON found in GOOGLE_PLAY_SERVICE_ACCOUNT_JSON or GOOGLE_APPLICATION_CREDENTIALS.",
    );
    process.exit(1);
  }

  console.log(`🚀 Starting Google Play upload...`);
  console.log(`📦 Package: ${packageName}`);
  console.log(
    `🎯 Tracks: ${tracks.join(", ")} (status: ${status}${staged ? `, ${userFraction * 100}% of users` : ""})`,
  );
  console.log(`📁 AAB: ${aabPath} (${(fs.statSync(aabPath).size / 1024 / 1024).toFixed(2)} MB)`);

  try {
    const call = api(await accessToken(credentials));
    const app = `${API}/${encodeURIComponent(packageName)}`;

    // 1. Create a new edit
    console.log(`>> Creating new edit for ${packageName}...`);
    const editId = (await call("POST", `${app}/edits`, {})).id;
    if (!editId) throw new Error("Failed to create edit ID");
    console.log(`>> Edit created (ID: ${editId})`);
    const edit = `${app}/edits/${editId}`;

    // 2. Upload the bundle, unless Play already has this versionCode (a re-run adding a track):
    // Play refuses a second upload of a versionCode.
    const existing = (await call("GET", `${edit}/bundles`)).bundles ?? [];
    let versionCode = existing.find((b) => String(b.versionCode) === appVersionCode)?.versionCode;
    if (versionCode) {
      console.log(`>> Play already has versionCode ${versionCode}; reusing it.`);
    } else {
      console.log(`>> Uploading .aab bundle...`);
      const uploaded = await call(
        "POST",
        `${UPLOAD}/${encodeURIComponent(packageName)}/edits/${editId}/bundles?uploadType=media`,
        new Uint8Array(fs.readFileSync(aabPath)),
        { "content-type": "application/octet-stream" },
      );
      versionCode = uploaded.versionCode;
      console.log(`>> Bundle uploaded successfully! VersionCode: ${versionCode}`);
    }
    // The Console lists releases by this name; the bare versionCode ("v49") read like a semver tag.
    const releaseName = process.env.PLAY_STORE_RELEASE_NAME || `${appVersion} (${versionCode})`;

    // 3. Assign to each track
    for (const track of tracks) {
      console.log(`>> Updating track '${track}' with versionCode ${versionCode}...`);
      await call("PUT", `${edit}/tracks/${encodeURIComponent(track)}`, {
        track,
        releases: [
          {
            name: releaseName,
            versionCodes: [String(versionCode)],
            status,
            ...(staged ? { userFraction } : {}),
            releaseNotes: [{ language: "en-US", text: releaseNotes }],
          },
        ],
      });
      console.log(`>> Track '${track}' updated.`);
    }

    // 4. Commit edit
    console.log(`>> Committing edit...`);
    const committed = await call("POST", `${edit}:commit`);
    console.log(
      `✅ Success! Release "${releaseName}" committed to Google Play (${tracks.join(", ")}, ${status}). Edit ID: ${committed.id}`,
    );
  } catch (error) {
    console.error(`❌ Google Play upload failed:`, error.message || error);
    process.exit(1);
  }
}

main();
