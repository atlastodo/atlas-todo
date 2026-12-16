#!/usr/bin/env node
// The third-party code Atlas Todo ships, and its licences.
//
// The Flutter app's Dart packages: everything reachable from apps/flutter's non-dev dependencies
// (`flutter pub deps --json`), read where `flutter pub get` put them (.dart_tool/
// package_config.json). Core's packages (atlas_client, atlas_core) are Atlas's own code under the
// same licence, so they are walked for their dependencies but not listed; the Flutter SDK's own
// notices travel in every build's assets/NOTICES. With --rust, also the `atlas-todo` CLI's crates.
//
// Usage:
//   node scripts/third-party-licenses.mjs --check          # fail on a licence outside ALLOW
//   node scripts/third-party-licenses.mjs --notices FILE   # write the notices file (Dart)
//   node scripts/third-party-licenses.mjs --notices FILE --rust   # and the CLI's Rust crates (cargo on PATH)
//
// Needs flutter on PATH (and runs `flutter pub get`). A Dart package declares no SPDX licence, so
// its licence is recognised from its LICENSE text; one not recognised fails --check for a human
// to review.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const ROOT = path.resolve(import.meta.dirname, "..");
const APP = path.join(ROOT, "apps/flutter");
// First-party packages from the core repository: not third-party code.
const FIRST_PARTY = new Set(["atlas_client", "atlas_core", "atlas_sdk", "atlas_todo"]);

// The core repository's deny.toml list (each checked to be compatible with AGPL-3.0-only).
const ALLOW = new Set(["MIT", "Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC", "Zlib", "Unicode-3.0", "MPL-2.0"]);

/** The licence a LICENSE text states, by its tell-tale phrases. */
function classify(text) {
  const t = text.replace(/\s+/g, " ");
  if (/Apache License,? Version 2\.0/i.test(t)) return "Apache-2.0";
  if (/Mozilla Public License,? (version|v\.?) ?2\.0/i.test(t)) return "MPL-2.0";
  if (/Permission is hereby granted, free of charge/i.test(t)) return "MIT";
  if (/Permission to use, copy, modify, and\/or distribute this software for any purpose/i.test(t)) return "ISC";
  if (/This software is provided 'as-is'/i.test(t) && /altered source versions/i.test(t)) return "Zlib";
  if (/Redistribution and use in source and binary forms/i.test(t)) {
    return /(endorse or promote|names? of (its|the) (copyright holder|contributors))/i.test(t) ? "BSD-3-Clause" : "BSD-2-Clause";
  }
  return "UNKNOWN";
}

function dartPackages() {
  execFileSync("flutter", ["pub", "get"], { cwd: APP, stdio: ["ignore", "ignore", "inherit"] });
  const deps = JSON.parse(execFileSync("flutter", ["pub", "deps", "--json"], { cwd: APP, encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
  const byName = new Map(deps.packages.map((p) => [p.name, p]));
  const root = deps.packages.find((p) => p.kind === "root");
  const seen = new Set();
  const queue = [...root.dependencies];
  while (queue.length) {
    const name = queue.shift();
    if (seen.has(name)) continue;
    seen.add(name);
    queue.push(...(byName.get(name)?.dependencies ?? []));
  }
  const config = JSON.parse(fs.readFileSync(path.join(APP, ".dart_tool/package_config.json"), "utf8"));
  const dirs = new Map(
    config.packages.map((p) => [p.name, new URL(p.rootUri, `file://${path.join(APP, ".dart_tool")}/`).pathname]),
  );
  return [...seen]
    .filter((name) => !FIRST_PARTY.has(name))
    .map((name) => byName.get(name))
    // The Flutter SDK's packages (flutter, sky_engine, …) come with the SDK, whose notices every
    // build carries.
    .filter((p) => p && p.source !== "sdk")
    .map((p) => {
      const dir = dirs.get(p.name);
      const texts = licenseTexts(dir);
      return { name: p.name, version: p.version, license: texts.length ? classify(texts[0]) : "UNKNOWN", dir };
    })
    .sort((a, b) => a.name.localeCompare(b.name));
}

function licenseTexts(dir) {
  let files;
  try {
    files = fs.readdirSync(dir);
  } catch {
    return [];
  }
  return files
    .filter((f) => /^(licen[cs]e|copying|notice)([-_.].*)?$/i.test(f))
    .filter((f) => fs.statSync(path.join(dir, f)).isFile())
    .sort()
    .map((f) => fs.readFileSync(path.join(dir, f), "utf8").trim());
}

function rustPackages() {
  const meta = JSON.parse(
    execFileSync(
      "cargo",
      [
        "metadata",
        "--format-version",
        "1",
        "--locked",
        "--filter-platform",
        "x86_64-unknown-linux-gnu",
      ],
      { cwd: ROOT, encoding: "utf8", maxBuffer: 256 * 1024 * 1024 },
    ),
  );
  const byId = new Map(meta.packages.map((p) => [p.id, p]));
  const nodes = new Map(meta.resolve.nodes.map((n) => [n.id, n]));
  // The Rust program a release ships: the `atlas-todo` CLI (with core's atlas-client).
  const shipped = ["atlas-todo-cli"];
  const roots = meta.packages.filter((p) => shipped.includes(p.name));
  const seen = new Set();
  const queue = roots.map((p) => p.id);
  while (queue.length) {
    const id = queue.shift();
    if (seen.has(id)) continue;
    seen.add(id);
    for (const dep of nodes.get(id)?.deps ?? []) {
      if (dep.dep_kinds.some((k) => k.kind === null)) queue.push(dep.pkg);
    }
  }
  const workspace = new Set(meta.workspace_members);
  return [...seen]
    .filter((id) => !workspace.has(id))
    .map((id) => byId.get(id))
    .map((p) => ({
      name: p.name,
      version: p.version,
      license: p.license ?? (p.license_file ? `see ${p.license_file}` : "UNKNOWN"),
      dir: path.dirname(p.manifest_path),
    }))
    .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version));
}

function writeNotices(file, withRust = false) {
  const out = [
    "Atlas Todo third-party notices",
    "",
    "Atlas Todo is licensed under the GNU Affero General Public License v3.0 only. It includes the",
    "third-party software below, each under its own licence. Packages with identical licence texts",
    "share one copy of the text. The Flutter SDK's own notices are in each build (assets/NOTICES).",
    "",
  ];
  const section = (title, pkgs) => {
    // Group packages by their exact licence text, so the many identical texts appear once.
    const groups = new Map();
    for (const p of pkgs) {
      const texts = licenseTexts(p.dir);
      const key = texts.length ? texts.join("\n\n") : `(No licence file is included; the package declares: ${p.license})`;
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(`${p.name} ${p.version} (${p.license})`);
    }
    out.push("=".repeat(78), title, "=".repeat(78), "");
    for (const [text, names] of groups) {
      out.push(...names, "", text, "", "-".repeat(78), "");
    }
  };
  section("Dart packages (the web, Android and Linux apps)", dartPackages());
  if (withRust) section("Rust crates (the atlas-todo CLI)", rustPackages());
  fs.writeFileSync(file, out.join("\n"));
  console.log(`Wrote ${file} (${(fs.statSync(file).size / 1024).toFixed(0)} KiB)`);
}

if (import.meta.main ?? process.argv[1] === import.meta.filename) {
  const args = process.argv.slice(2);
  if (args.includes("--check")) {
    const bad = dartPackages().filter((p) => !ALLOW.has(p.license));
    for (const p of bad) console.error(`${p.name}@${p.version}: ${p.license}`);
    if (bad.length) {
      console.error(
        `\n${bad.length} shipped Dart package(s) with a licence outside the allow-list (or not recognised) in scripts/third-party-licenses.mjs. ` +
          "Review each; add a licence to ALLOW only if it is compatible with AGPL-3.0-only.",
      );
      process.exit(1);
    }
    console.log("Every shipped Dart package has an allowed licence.");
  }
  const at = args.indexOf("--notices");
  if (at >= 0) writeNotices(args[at + 1], args.includes("--rust"));
}
