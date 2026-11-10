// Próximo número de build para uma versão do app: o maior já enviado à Apple naquela versão + 1 (1 se não houver).
// Uso: node scripts/proximo-build.mjs <versão>   (lê ASC_KEY_ID, ASC_ISSUER_ID e ASC_KEY_PATH do ambiente)
// Só Node (crypto e fetch nativos): assina o JWT ES256 da API do App Store Connect sem bibliotecas.
import { readFileSync } from "node:fs";
import { createPrivateKey, sign } from "node:crypto";

const BUNDLE_ID = "com.treinonowatch.app";
const versao = process.argv[2];
const { ASC_KEY_ID: kid, ASC_ISSUER_ID: iss, ASC_KEY_PATH: keyPath } = process.env;
if (!versao || !kid || !iss || !keyPath) {
  console.error("Uso: ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_KEY_PATH=… node scripts/proximo-build.mjs <versão>");
  process.exit(2);
}

const b64 = (x) => Buffer.from(typeof x === "string" ? x : JSON.stringify(x)).toString("base64url");
const agora = Math.floor(Date.now() / 1000);
const corpo = `${b64({ alg: "ES256", kid, typ: "JWT" })}.${b64({ iss, iat: agora, exp: agora + 600, aud: "appstoreconnect-v1" })}`;
const assinatura = sign("sha256", Buffer.from(corpo), { key: createPrivateKey(readFileSync(keyPath)), dsaEncoding: "ieee-p1363" });
const token = `${corpo}.${assinatura.toString("base64url")}`;

async function api(path) {
  const r = await fetch(`https://api.appstoreconnect.apple.com${path}`, { headers: { authorization: `Bearer ${token}` } });
  if (!r.ok) throw new Error(`${path}: HTTP ${r.status} ${(await r.text()).slice(0, 300)}`);
  return r.json();
}

const app = (await api(`/v1/apps?filter[bundleId]=${BUNDLE_ID}&fields[apps]=bundleId`)).data[0];
if (!app) throw new Error(`App ${BUNDLE_ID} não encontrado no App Store Connect.`);
const pre = (await api(`/v1/apps/${app.id}/preReleaseVersions?fields[preReleaseVersions]=version&limit=200`)).data
  .find((v) => v.attributes.version === versao);
let maior = 0;
if (pre) {
  const builds = (await api(`/v1/preReleaseVersions/${pre.id}/builds?fields[builds]=version&limit=200`)).data;
  for (const b of builds) {
    const n = Number(b.attributes.version);
    if (Number.isInteger(n) && n > maior) maior = n;
  }
}
console.log(maior + 1);
