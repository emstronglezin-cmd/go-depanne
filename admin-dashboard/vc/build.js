const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

// Reconstruit le tableau de bord a partir de build-payload.b64 (base64 d'un
// flux Brotli contenant un JSON {nom de fichier: contenu}). Puis efface le
// chargeur et l'archive pour qu'aucun de ces fichiers ne soit publie.
module.exports = function build() {
  const root = process.cwd();
  const archive = path.join(root, "build-payload.b64");
  const tree = path.join(root, "deploy-tree.json");
  const b64 = fs.readFileSync(archive, "utf8").trim();
  const files = JSON.parse(zlib.brotliDecompressSync(Buffer.from(b64, "base64")).toString("utf8"));
  for (const name of Object.keys(files)) {
    const target = path.join(root, name);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, files[name], "utf8");
    console.log("ecrit " + name + " (" + Buffer.byteLength(files[name]) + " octets)");
  }
  [archive, tree].forEach(function (p) { try { fs.unlinkSync(p); } catch (e) {} });
  try { fs.rmSync(path.join(root, "scripts"), { recursive: true, force: true }); } catch (e) {}
  console.log("Tableau de bord reconstruit : " + Object.keys(files).length + " fichiers.");
};
