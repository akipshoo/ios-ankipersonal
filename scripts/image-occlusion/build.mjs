// Bundles the renderer from our pinned Anki submodule, keeping mask geometry upstream.
import { build } from "esbuild";
import { readFile, writeFile, mkdir } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const source = resolve(root, "anki-upstream/ts/routes/image-occlusion");
const output = resolve(root, "AnkiApp/Resources");
await mkdir(output, { recursive: true });
const constants = (await readFile(resolve(source, "tools/lib.ts"), "utf8"))
    .replace(/\r\n/g, "\n")
    .split("\n").filter(line => /^export const [A-Z_]+ = /.test(line)).join("\n");
if (!constants.includes("SHAPE_MASK_COLOR") || !constants.includes("TEXT_FONT_FAMILY")) {
    throw new Error("Upstream renderer constants changed; inspect before bundling.");
}
await build({
    absWorkingDir: root,
    entryPoints: [resolve(here, "entry.ts")],
    outfile: resolve(output, "image-occlusion.js"),
    bundle: true, format: "iife", platform: "browser", target: "safari18",
    nodePaths: [resolve(here, "node_modules")],
    minify: true, legalComments: "eof",
    banner: { js: "// Anki image occlusion renderer; Ankitects Pty Ltd and contributors. AGPL-3.0-or-later.\n// Source: anki-upstream at the commit pinned in this repository; scripts/image-occlusion/build.mjs." },
    plugins: [{
        name: "review-only-support",
        setup(plugin) {
            plugin.onLoad({ filter: /image-occlusion[\\/]review\.ts$/ }, async args => {
                let contents = await readFile(args.path, "utf8");
                // The host supplies resize handling for its persistent document.
                const oldResize = /    window\.addEventListener\("load", \(\) => \{\s*window\.addEventListener\("resize", \(\) => setupImageOcclusion\(setupOptions\)\);\s*\}\);/;
                if (!oldResize.test(contents)) throw new Error("Inspect changed upstream IO resize setup.");
                contents = contents.replace(oldResize, "");
                const draw = "    drawShapes(canvas, setupOptions?.onWillDrawShapes, setupOptions?.onDidDrawShapes);";
                if (!contents.includes(draw)) throw new Error("Inspect changed upstream IO setup.");
                contents = contents.replace(draw, "    hide = false;\n" + draw);
                return { contents, loader: "ts", resolveDir: dirname(args.path) };
            });
            // The reviewer only needs constants from the editor's tools module.
            plugin.onResolve({ filter: /\/tools\/lib$/ }, args => ({ path: args.path, namespace: "constants" }));
            plugin.onLoad({ filter: /.*/, namespace: "constants" }, () => ({ contents: constants, loader: "ts" }));
            // Only the missing-image message uses i18n here. Normal card text is localized by Rust.
            plugin.onResolve({ filter: /^@generated\/ftl$/ }, () => ({ path: "messages", namespace: "support" }));
            plugin.onResolve({ filter: /^@tslib\/i18n$/ }, () => ({ path: "i18n", namespace: "support" }));
            plugin.onLoad({ filter: /.*/, namespace: "support" }, args => ({
                contents: args.path === "messages"
                    ? 'export function notetypeErrorNoImageToShow() { return "Image not found. Finish media sync and try again."; }'
                    : 'export const ModuleName = {NOTETYPES: 0}; export async function setupI18n() {}',
                loader: "ts",
            }));
        },
    }],
});
const css = (await readFile(resolve(source, "review.scss"), "utf8"))
    .replace(/\r\n/g, "\n")
    .split("\n").filter(line => !line.trimStart().startsWith("//")).join("\n");
await writeFile(resolve(output, "image-occlusion.css"), css, "utf8");
await writeFile(resolve(output, "image-occlusion-NOTICES.txt"),
    "Anki renderer: Ankitects Pty Ltd and contributors, AGPL-3.0-or-later.\n"
    + "Source is pinned by the anki-upstream submodule. See repository LICENSE.\n\n"
    + await readFile(resolve(here, "node_modules/fabric/LICENSE"), "utf8"), "utf8");
console.log("Bundled pinned Anki image-occlusion renderer and layout.");
