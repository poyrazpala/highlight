// Runs ChromeExtension/backend.js outside the browser, on the dictionary the app ships.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

export const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function build(tool) {
  const directory = mkdtempSync(path.join(tmpdir(), "highlight-build-"));
  const output = path.join(directory, "output");
  execFileSync("python3", ["-B", path.join(root, "tools", tool), "--output", output]);
  return { output, remove: () => rmSync(directory, { recursive: true, force: true }) };
}
export const buildExtension = () => build("build_chrome_extension.py");
export const buildWebApp = () => build("build_web_app.py");

/// `parts` supplies the dictionary piecemeal, as the userscript does.
export function loadBackend(extension, { fetch, parts } = {}) {
  const stored = new Map();
  const chrome = {
    runtime: { getURL: (name) => name },
    storage: {
      local: {
        get: async (key) => (stored.has(key) ? { [key]: structuredClone(stored.get(key)) } : {}),
        set: async (items) => Object.entries(items).forEach(([k, v]) => stored.set(k, structuredClone(v))),
        remove: async (key) => void stored.delete(key)
      }
    }
  };
  const readFile = async (name) => ({ json: async () => JSON.parse(readFileSync(path.join(extension, name), "utf8")) });
  const context = vm.createContext({ chrome, crypto, fetch: fetch || readFile, highlightDictionaryParts: parts });
  vm.runInContext(readFileSync(path.join(extension, "backend.js"), "utf8"), context);
  return { send: context.highlightBackend, stored };
}
