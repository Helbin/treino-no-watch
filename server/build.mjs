// Gera dist/worker.js (um arquivo só) com o painel embutido. Uso: node build.mjs
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
const here = new URL(".", import.meta.url);
const src = readFileSync(new URL("src/worker.js", here), "utf8");
const painel = readFileSync(new URL("src/painel.html", here), "utf8");
const line = 'import PAINEL_HTML from "./painel.html";';
if (!src.includes(line)) throw new Error("import do painel não encontrado");
const out = src.replace(line, `const PAINEL_HTML = ${JSON.stringify(painel)};`);
mkdirSync(new URL("dist/", here), { recursive: true });
writeFileSync(new URL("dist/worker.js", here), out);
console.log(`dist/worker.js: ${(out.length / 1024).toFixed(1)} KB`);
