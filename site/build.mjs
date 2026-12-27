// Writes the website to build/site: English at the root, French in fr/, Spanish in es/.
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import strings from "./strings.mjs";

const site = "https://kiru42.github.io/Gribouy/";
const here = new URL("./", import.meta.url), out = new URL("../build/site/", import.meta.url);
const template = readFileSync(new URL("template.html", here), "utf8");
const languages = Object.keys(strings);
const folder = lang => (lang === "en" ? "" : `${lang}/`);

rmSync(out, { recursive: true, force: true });
cpSync(new URL("public/", here), out, { recursive: true });

for (const lang of languages) {
  const base = lang === "en" ? "" : "../";
  const values = {
    ...strings[lang],
    lang, base, site,
    // The root sends visitors to their language, unless they picked one.
    redirect: lang === "en" ? `<script>
try {
  const wanted = localStorage.language ?? navigator.languages.map(l => l.slice(0, 2)).find(l => ${JSON.stringify(languages)}.includes(l));
  if (wanted === "fr" || wanted === "es") location.replace(wanted + "/");
} catch {}
</script>\n` : "",
    steps: strings[lang].steps.map(s => `<li>${s}</li>`).join(""),
    alternates: [
      `<link rel="canonical" href="${site}${folder(lang)}">`,
      ...languages.map(l => `<link rel="alternate" hreflang="${l}" href="${site}${folder(l)}">`),
      `<link rel="alternate" hreflang="x-default" href="${site}">`,
    ].join("\n"),
    switcher: languages.map(l => `<a href="${base}${folder(l) || "./"}" lang="${l}" hreflang="${l}"${l === lang ? ' aria-current="page"' : ""}>${strings[l].name}</a>`).join(""),
  };
  const page = template.replace(/{{(\w+)}}/g, (_, key) => {
    if (values[key] === undefined) throw new Error(`${lang}: no text for "${key}"`);
    return values[key];
  });
  mkdirSync(new URL(folder(lang), out), { recursive: true });
  writeFileSync(new URL(`${folder(lang)}index.html`, out), page);
}
