#!/usr/bin/env node
/**
 * Go Dépanne — Console d'administration : chaîne de build.
 *
 * Source unique de vérité : src_app.js (logique) + template.html (coquille HTML/CSS).
 * Sorties :
 *   - index.html        → fichier autonome, JavaScript INLINE (aperçu Arena, tests, archive)
 *   - dist/index.html   → même page mais <script src="./app.js"> (déploiement Vercel, CSP sans unsafe-inline)
 *   - dist/app.js       → JavaScript servi en fichier séparé
 *   - dist/vercel.json  → en-têtes de sécurité
 *
 * Aucune dépendance externe : un simple remplacement de marqueur.
 */
import { readFileSync, writeFileSync, mkdirSync, copyFileSync, readdirSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = join(dirname(fileURLToPath(import.meta.url)), "..");
const js = readFileSync(join(here, "src", "src_app.js"), "utf8");
const tpl = readFileSync(join(here, "src", "template.html"), "utf8");
const MARK = "<!-- BUILD:APP_SCRIPT -->";

if (!tpl.includes(MARK)) {
  console.error("template.html ne contient pas le marqueur " + MARK);
  process.exit(1);
}

// 1. Version autonome (inline)
const inlineTag = "<script>\n" + js + "  </script>";
writeFileSync(join(here, "index.html"), tpl.replace(MARK, () => inlineTag), "utf8");

// 2. Version déployée (fichiers séparés)
mkdirSync(join(here, "dist"), { recursive: true });
const extTag = '<script src="./app.js" defer></script>';
writeFileSync(join(here, "dist", "index.html"), tpl.replace(MARK, () => extTag), "utf8");
writeFileSync(join(here, "dist", "app.js"), js, "utf8");

// 3. En-têtes de sécurité (CSP stricte : pas de 'unsafe-inline' pour les scripts)
const vercelJson = {
  $schema: "https://openapi.vercel.sh/vercel.json",
  version: 2,
  public: false,
  cleanUrls: true,
  trailingSlash: false,
  headers: [
    {
      source: "/(.*)",
      headers: [
        { key: "X-Frame-Options", value: "DENY" },
        { key: "X-Content-Type-Options", value: "nosniff" },
        { key: "Referrer-Policy", value: "no-referrer" },
        { key: "Permissions-Policy", value: "geolocation=(), microphone=(), camera=()" },
        { key: "Strict-Transport-Security", value: "max-age=31536000; includeSubDomains" },
        {
          key: "Content-Security-Policy",
          value: [
            "default-src 'self'",
            "script-src 'self'",
            "style-src 'self' 'unsafe-inline'",
            "img-src 'self' data: blob: https://ymrrjhxzuvjpgnjebnnm.supabase.co",
            "connect-src 'self' https://ymrrjhxzuvjpgnjebnnm.supabase.co wss://ymrrjhxzuvjpgnjebnnm.supabase.co",
            "frame-ancestors 'none'",
            "base-uri 'none'",
            "form-action 'self'",
            "object-src 'none'",
          ].join("; "),
        },
        { key: "X-Robots-Tag", value: "noindex, nofollow, noarchive" },
      ],
    },
    {
      source: "/app.js",
      headers: [{ key: "Cache-Control", value: "public, max-age=0, must-revalidate" }],
    },
  ],
};
writeFileSync(join(here, "dist", "vercel.json"), JSON.stringify(vercelJson, null, 2) + "\n", "utf8");

// 4. Nettoyage des fichiers obsolètes à la racine (l'ancien déploiement 1 fichier)
rmSync(join(here, "vercel.json"), { force: true });

console.log(
  "construit : index.html (" + readFileSync(join(here, "index.html")).length + " o) · " +
  "dist/ (" + readdirSync(join(here, "dist")).join(", ") + ")"
);
