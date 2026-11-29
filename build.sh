#!/bin/sh
# Builds the website into ./site from ./src.
#   src/page.html  -> site/index.html (site + questionnaire + hidden team space)
#   SITE_URL sets the public address used by Google (canonical, sitemap, share image).
#   On Netlify, the site address is picked up automatically from $URL.
set -e
cd "$(dirname "$0")"
SITE_URL="${SITE_URL:-${URL:-https://caia-ai.netlify.app}}"
SITE_URL="${SITE_URL%/}"
rm -rf site && mkdir -p site
TITLE="Caia · L’IA qui répond aux questions des commerçants"
DESC="Caia, l’IA des commerçants : posez vos questions sur vos clients, avis Google, Uber Eats, fournisseurs ou rendez-vous. Réponse immédiate et gratuite."
{
  printf '<!doctype html>\n<html lang="fr">\n<head>\n<meta charset="utf-8">\n'
  printf '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n'
  printf '<title>%s</title>\n<meta name="description" content="%s">\n' "$TITLE" "$DESC"
  printf '<link rel="canonical" href="%s/">\n<meta name="robots" content="index, follow">\n' "$SITE_URL"
  printf '<meta name="theme-color" content="#FFFFFF">\n<link rel="icon" href="/favicon.svg" type="image/svg+xml">\n<link rel="apple-touch-icon" href="/apple-touch-icon.png">\n'
  printf '<meta property="og:type" content="website">\n<meta property="og:locale" content="fr_FR">\n<meta property="og:site_name" content="Caia">\n'
  printf '<meta property="og:title" content="%s">\n<meta property="og:description" content="%s">\n' "$TITLE" "$DESC"
  printf '<meta property="og:url" content="%s/">\n<meta property="og:image" content="%s/og.png">\n<meta property="og:image:width" content="1200">\n<meta property="og:image:height" content="630">\n' "$SITE_URL" "$SITE_URL"
  printf '<meta name="twitter:card" content="summary_large_image">\n<meta name="twitter:title" content="%s">\n<meta name="twitter:description" content="%s">\n<meta name="twitter:image" content="%s/og.png">\n' "$TITLE" "$DESC" "$SITE_URL"
  printf '<script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"Organization","name":"Caia","url":"%s/","logo":"%s/apple-touch-icon.png"},{"@type":"WebSite","name":"Caia","url":"%s/","inLanguage":"fr-FR"}]}</script>\n' "$SITE_URL" "$SITE_URL" "$SITE_URL"
  # Page head from the source, without its own <title>, description and preview-only tags
  sed -n '1,/<\/style>/p' src/page.html | grep -v -e '^<title>' -e 'claude:viewport' -e '^<meta name="description"'
  printf '</head>\n<body>\n<script src="/config.js"></script>\n'
  sed -n '/<\/style>/,$p' src/page.html | sed '1d'
  printf '</body>\n</html>\n'
} > site/index.html
node -e 'import("./config/public.mjs").then(m => require("fs").writeFileSync("site/config.js", "window.CAIA_CONFIG = " + JSON.stringify(m.default) + ";\n"))'
cp src/assets/favicon.svg src/assets/og.png site/
[ -f src/assets/apple-touch-icon.png ] && cp src/assets/apple-touch-icon.png site/
# Google Search Console ownership file (keep it, or the site loses its verification)
cp src/assets/google*.html site/ 2>/dev/null || true
printf 'User-agent: *\nAllow: /\n\nSitemap: %s/sitemap.xml\n' "$SITE_URL" > site/robots.txt
# Pages for Google (one per keyword) and the sitemap listing every page
node seo/build-pages.mjs "$SITE_URL" site
# Home page: plain-text content for search engines (replaced by the app as soon as it loads) and links to every page
node -e '
const fs = require("fs"), f = "site/index.html", links = fs.readFileSync("site/.seo-links.html", "utf8");
const home = `<main><h1>Caia, l’IA qui répond à toutes les questions de votre commerce</h1><p>Restaurants, cafés, boulangeries, boucheries, coiffeurs, garages, boutiques : posez votre question sur vos clients, vos avis Google, Uber Eats, vos fournisseurs ou vos rendez-vous. Caia répond tout de suite, gratuitement, et Nathan peut mettre en place les solutions pour vous, sans engagement.</p><nav>${links}</nav></main>`;
fs.writeFileSync(f, fs.readFileSync(f, "utf8").replace("<!--STATIC_HOME-->", home).replace("<!--SEO_LINKS-->", links));
fs.unlinkSync("site/.seo-links.html");
'
echo "Built ./site for $SITE_URL"
# Security policy: only our own scripts may run (the inline script is allowed by its fingerprint, recomputed at each build)
node -e '
const fs = require("fs"), crypto = require("crypto");
const html = fs.readFileSync("site/index.html", "utf8");
const hashes = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => `'"'"'sha256-${crypto.createHash("sha256").update(m[1]).digest("base64")}'"'"'`);
let db = ""; try { db = new URL(fs.readFileSync("site/config.js", "utf8").match(/https:\/\/[^"'"'"']+/)[0]).origin; } catch (e) {}
const csp = ["default-src '"'"'self'"'"'", `script-src '"'"'self'"'"' ${hashes.join(" ")}`, "style-src '"'"'self'"'"' '"'"'unsafe-inline'"'"' https://fonts.googleapis.com", "font-src https://fonts.gstatic.com", `connect-src '"'"'self'"'"' ${db}`.trim(), "img-src '"'"'self'"'"' data:", "object-src '"'"'none'"'"'", "base-uri '"'"'none'"'"'", "form-action '"'"'self'"'"'", "frame-ancestors '"'"'none'"'"'"].join("; ");
fs.writeFileSync("site/_headers", `/*\n  Content-Security-Policy: ${csp}\n`);
console.log("CSP: " + hashes.length + " script(s) autorisé(s)");
'
