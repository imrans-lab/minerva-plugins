// Minerva loads the manifest's HTML as one document. Inline the local UI
// sources so installed plugins require no browser asset server or Node.
import { readFileSync, writeFileSync } from "node:fs";

const source = new URL("src/", import.meta.url);
const output = new URL("MusicStudio.html", import.meta.url);
const template = readFileSync(new URL("panel.template.html", source), "utf8");
const page = template.replace(
  /^[ \t]*\/\* @include ([a-z.]+) \*\/[ \t]*$/gm,
  (_, name) => {
    const text = readFileSync(new URL(name, source), "utf8");
    if (/<\/(?:script|style)\b/i.test(text)) {
      throw new Error(`${name} contains an embedded closing tag`);
    }
    return text.trimEnd();
  },
);
if (page.includes("/* @include") || page === template) {
  throw new Error(
    "The panel template contains an unresolved or missing include.",
  );
}
if (process.argv.includes("--check")) {
  if (readFileSync(output, "utf8") !== page) {
    throw new Error("Run node music-studio/ui/build.mjs to update the panel.");
  }
} else {
  writeFileSync(output, page);
}
