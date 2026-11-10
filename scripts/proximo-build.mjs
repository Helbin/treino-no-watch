// Próximo número de build para uma versão do app: o maior já enviado à Apple naquela versão + 1 (1 se não houver).
// Uso: node scripts/proximo-build.mjs <versão>   (lê ASC_KEY_ID, ASC_ISSUER_ID e ASC_KEY_PATH do ambiente)
// Só Node (crypto e fetch nativos): assina o JWT ES256 da API do App Store Connect sem bibliotecas.
import { readFileSync } from "node:fs";
import { createPrivateKey, sign } from "node:crypto";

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
  // A API da Apple às vezes devolve 5xx passageiro: tenta de novo algumas vezes antes de desistir.
  for (let tentativa = 1; ; tentativa++) {
    const r = await fetch(`https://api.appstoreconnect.apple.com${path}`, { headers: { authorization: `Bearer ${token}` } });
    if (r.ok) return r.json();
    if (r.status < 500 || tentativa >= 4) throw new Error(`${path}: HTTP ${r.status} ${(await r.text()).slice(0, 300)}`);
    await new Promise((ok) => setTimeout(ok, 3000 * tentativa));
  }
}

// ID do app no App Store Connect (não é segredo). ASC_APP_ID permite trocar sem mexer no código.
const appId = process.env.ASC_APP_ID || "6833029517";
let maior = 0;
const considera = (versaoCurta, numero) => {
  const n = Number(numero);
  if (versaoCurta === versao && Number.isInteger(n) && n > maior) maior = n;
};
// 1) Envios (inclui os que a Apple ainda está processando e por isso não aparecem como build).
for (const u of (await api(`/v1/apps/${appId}/buildUploads?limit=200`)).data) {
  considera(u.attributes.cfBundleShortVersionString, u.attributes.cfBundleVersion);
}
// 2) Builds registrados (complemento; se a Apple falhar aqui, os envios já bastam).
try {
  const pre = (await api(`/v1/apps/${appId}/preReleaseVersions?fields[preReleaseVersions]=version&limit=200`)).data
    .find((v) => v.attributes.version === versao);
  if (pre) {
    for (const b of (await api(`/v1/preReleaseVersions/${pre.id}/builds?fields[builds]=version&limit=200`)).data) {
      considera(versao, b.attributes.version);
    }
  }
} catch (e) {
  console.error(`(aviso) consulta de builds falhou, usando só os envios: ${String(e.message).split("\n")[0]}`);
}
console.log(maior + 1);
