// Builds one static, fast page per keyword (no JavaScript needed), plus the sitemap.
// Usage: node seo/build-pages.mjs <site url> <output dir>
import { mkdirSync, writeFileSync } from 'node:fs';
import { PAGES } from './pages.mjs';

const SITE = (process.argv[2] || 'https://caia-ai.netlify.app').replace(/\/$/, '');
const OUT = process.argv[3] || 'site';
const TODAY = new Date().toISOString().slice(0, 10);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const json = o => JSON.stringify(o).replace(/</g, '\\u003c');

const CSS = `:root{--ink:#0A0A0B;--ink-2:#2A2A30;--muted:#6B6B74;--line:#E7E7EA;--bg:#F6F6F7;--brand:#FF5A1F;--brand-deep:#D9420B;--brand-soft:#FFF2EB}
*{box-sizing:border-box}html{color-scheme:light}body{margin:0;background:#FFFFFF;color:var(--ink);font:17px/1.6 Geist,system-ui,-apple-system,Segoe UI,Roboto,sans-serif;-webkit-font-smoothing:antialiased}
a{color:inherit}.wrap{max-width:760px;margin:0 auto;padding:0 20px}
header{border-bottom:1px solid var(--line)}header .wrap{display:flex;align-items:center;justify-content:space-between;height:64px}
.logo{font-weight:800;font-size:22px;letter-spacing:-.04em;text-decoration:none}.logo i{color:var(--brand);font-style:normal}
.top-cta{font-size:14px;font-weight:650;text-decoration:none;padding:8px 14px;border-radius:999px;background:var(--ink);color:#FFFFFF}
nav.crumbs{font-size:13.5px;color:var(--muted);margin:26px 0 0}nav.crumbs a{text-decoration:none}
h1{font-size:clamp(32px,6vw,48px);line-height:1.05;letter-spacing:-.045em;margin:14px 0 18px}
h2{font-size:24px;letter-spacing:-.03em;margin:40px 0 12px}
.lead{font-size:19px;color:var(--ink-2)}
ul.list{padding:0;list-style:none;display:grid;gap:10px}ul.list li{padding:12px 16px;border-radius:14px;background:var(--bg)}
ul.do li{background:var(--brand-soft)}
.cta{margin:36px 0;padding:26px;border-radius:24px;background:var(--ink);color:#FFFFFF}
.cta p{margin:0 0 16px;color:#C9C9D0}.cta b{display:block;font-size:22px;letter-spacing:-.03em;margin-bottom:6px;color:#FFFFFF}
.btn{display:inline-block;padding:14px 22px;border-radius:999px;background:var(--brand);color:#FFFFFF;font-weight:700;text-decoration:none}
details{border-bottom:1px solid var(--line);padding:14px 0}summary{font-weight:650;cursor:pointer}details p{margin:8px 0 0;color:var(--ink-2)}
.more{display:flex;flex-wrap:wrap;gap:8px;padding:0;list-style:none}.more a{display:inline-block;padding:8px 14px;border-radius:999px;border:1.5px solid var(--line);text-decoration:none;font-size:14.5px;font-weight:600}
footer{margin-top:56px;border-top:1px solid var(--line);padding:24px 0 48px;font-size:13.5px;color:var(--muted)}`;

function page(p) {
  const url = `${SITE}/${p.slug}/`, ask = `/?q=${encodeURIComponent(p.ask)}`;
  const ld = { '@context': 'https://schema.org', '@graph': [
    { '@type': 'WebPage', name: p.title, url, description: p.desc, inLanguage: 'fr-FR', isPartOf: { '@type': 'WebSite', name: 'Caia', url: SITE + '/' } },
    { '@type': 'BreadcrumbList', itemListElement: [{ '@type': 'ListItem', position: 1, name: 'Caia', item: SITE + '/' }, { '@type': 'ListItem', position: 2, name: p.h1, item: url }] },
    { '@type': 'FAQPage', mainEntity: p.faq.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })) },
  ] };
  const others = PAGES.filter(o => o.slug !== p.slug);
  return `<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(p.title)}</title>
<meta name="description" content="${esc(p.desc)}">
<link rel="canonical" href="${url}">
<meta name="robots" content="index, follow">
<meta name="theme-color" content="#FFFFFF">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<meta property="og:type" content="article"><meta property="og:locale" content="fr_FR"><meta property="og:site_name" content="Caia">
<meta property="og:title" content="${esc(p.title)}"><meta property="og:description" content="${esc(p.desc)}">
<meta property="og:url" content="${url}"><meta property="og:image" content="${SITE}/og.png">
<meta name="twitter:card" content="summary_large_image">
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Geist:wght@400;600;700;800&display=swap" rel="stylesheet">
<style>${CSS}</style>
<script type="application/ld+json">${json(ld)}</script>
</head>
<body>
<header><div class="wrap"><a class="logo" href="/">ca<i>i</i>a</a><a class="top-cta" href="${esc(ask)}">Poser ma question</a></div></header>
<main class="wrap">
  <nav class="crumbs" aria-label="Fil d’Ariane"><a href="/">Caia</a> › ${esc(p.h1)}</nav>
  <h1>${esc(p.h1)}</h1>
  <p class="lead">${esc(p.intro)}</p>
  <h2>Les problèmes qui reviennent le plus</h2>
  <ul class="list">${p.problems.map(x => `<li>${esc(x)}</li>`).join('')}</ul>
  <h2>Ce que vous pouvez faire dès cette semaine</h2>
  <ul class="list do">${p.actions.map(x => `<li>${esc(x)}</li>`).join('')}</ul>
  <div class="cta"><b>Posez votre question à Caia</b><p>${esc(p.how)}</p><a class="btn" href="${esc(ask)}">« ${esc(p.ask)} » →</a></div>
  <h2>Questions fréquentes</h2>
  ${p.faq.map(([q, a]) => `<details><summary>${esc(q)}</summary><p>${esc(a)}</p></details>`).join('\n  ')}
  <h2>Caia vous aide aussi pour</h2>
  <ul class="more">${others.map(o => `<li><a href="/${o.slug}/">${esc(o.short)}</a></li>`).join('')}</ul>
</main>
<footer><div class="wrap">Caia, l’IA des commerçants de quartier. Gratuit, sans inscription. <a href="/#mentions">Mentions légales et confidentialité</a></div></footer>
</body>
</html>
`;
}

for (const p of PAGES) {
  mkdirSync(`${OUT}/${p.slug}`, { recursive: true });
  writeFileSync(`${OUT}/${p.slug}/index.html`, page(p));
}
const urls = [`${SITE}/`, ...PAGES.map(p => `${SITE}/${p.slug}/`)];
writeFileSync(`${OUT}/sitemap.xml`, `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls.map((u, i) => `  <url><loc>${u}</loc><lastmod>${TODAY}</lastmod><changefreq>${i ? 'monthly' : 'weekly'}</changefreq><priority>${i ? '0.8' : '1.0'}</priority></url>`).join('\n')}
</urlset>
`);
// Links for the home page, so Google finds every page from the start.
writeFileSync(`${OUT}/.seo-links.html`, PAGES.map(p => `<a href="/${p.slug}/">${esc(p.short)}</a>`).join(' '));
console.log(`SEO: ${PAGES.length} pages + sitemap (${urls.length} adresses)`);
