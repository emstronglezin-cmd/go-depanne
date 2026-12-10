#!/usr/bin/env node
// Décompresse le bundle du tableau de bord (payload.b64, base64 d'un gzip JSON)
// vers la racine de sortie. Aucune dépendance externe : zlib natif de Node.
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const root = process.cwd();
const b64 = fs.readFileSync(path.join(__dirname, "payload.b64"), "utf8").trim();
const files = JSON.parse(zlib.gunzipSync(Buffer.from(b64, "base64")).toString("utf8"));
let n = 0;
for (const [name, content] of Object.entries(files)) {
  const target = path.join(root, name);
  fs.writeFileSync(target, content, "utf8");
  n += content.length;
  console.log("écrit " + name + " (" + Buffer.byteLength(content) + " octets)");
}
console.log("Tableau de bord : " + Object.keys(files).length + " fichiers, " + n + " octets.");
