#!/usr/bin/env node
// Comprueba que las tablas ES de los scripts inyectados cubren todas las
// cadenas que upstream pasa por L("...") en bridge.js, integration.js y privacy.js.
// Uso: node scripts/check-es-i18n.mjs
import { readFileSync } from "node:fs";

const files = ["bridge.js", "integration.js", "privacy.js"];
let failures = 0;

for (const name of files) {
  const src = readFileSync(new URL(`../src-tauri/resources/${name}`, import.meta.url), "utf8");

  const esAt = src.indexOf("var ES = {");
  const fnAt = src.indexOf("function L(", esAt);
  if (esAt === -1 || fnAt === -1) {
    console.error(`  FAIL ${name}: falta var ES = { ... } o function L(pt, en, tr)`);
    failures++;
    continue;
  }
  const esBlock = src.slice(esAt, fnAt);
  const keys = new Set(
    [...esBlock.matchAll(/^\s*"((?:[^"\\]|\\.)*)"\s*:/gm)].map((m) => m[1])
  );
  // \b evita confundir URL("image/png") con una llamada L().
  const used = new Set([...src.matchAll(/\bL\("((?:[^"\\]|\\.)*)"/g)].map((m) => m[1]));
  const missing = [...used].filter((k) => !keys.has(k));
  const extra = [...keys].filter((k) => !used.has(k));

  if (missing.length) {
    failures++;
    console.error(`  FAIL ${name}: faltan ${missing.length} clave(s) ES:`);
    for (const k of missing) console.error(`       L("${k}")`);
  } else {
    console.log(`  ok  ${name}: ${used.size}/${used.size} claves ES`);
  }
  if (extra.length) console.log(`  nota ${name}: claves ES sin uso (${extra.length}): ${extra.join(" | ")}`);
}

if (failures) {
  console.error(`\n${failures} fichero(s) con traducciones ES incompletas`);
  process.exit(1);
}
console.log("\ntodas las cadenas L() de los scripts inyectados tienen traducción ES");
