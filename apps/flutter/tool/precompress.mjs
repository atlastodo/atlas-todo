// N-14c: writes a brotli (.br) and a gzip (.gz) copy beside each compressible file of a web build,
// which core's server sends to browsers that take them (docs/self-hosting.md in atlastodo/atlas).
// Usage: node tool/precompress.mjs <build dir>
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const COMPRESSIBLE = /\.(js|mjs|wasm|json|html|css|svg|ttf|otf|txt|map|bin)$|\/NOTICES$|\/LICENSE$/;
const root = process.argv[2];
if (!root) {
  console.error("usage: precompress.mjs <build dir>");
  process.exit(2);
}

let before = 0;
let after = 0;
function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p);
    else if (COMPRESSIBLE.test(p) && !/\.(br|gz)$/.test(p)) {
      const data = fs.readFileSync(p);
      if (data.length < 1024) continue;
      const br = zlib.brotliCompressSync(data, {
        params: {
          // Top quality for small files; 9 for the big ones (engine, fonts) is nearly as small, far quicker.
          [zlib.constants.BROTLI_PARAM_QUALITY]: data.length > 524288 ? 9 : 11,
          [zlib.constants.BROTLI_PARAM_SIZE_HINT]: data.length,
        },
      });
      const gz = zlib.gzipSync(data, { level: 9 });
      // Only where it saves something: a server sends the original otherwise.
      if (br.length < data.length) fs.writeFileSync(`${p}.br`, br);
      if (gz.length < data.length) fs.writeFileSync(`${p}.gz`, gz);
      before += data.length;
      after += Math.min(br.length, data.length);
    }
  }
}
walk(root);
console.log(
  `precompressed ${(before / 1048576).toFixed(1)} MB to ${(after / 1048576).toFixed(1)} MB (brotli)`,
);
