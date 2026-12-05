import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium, webkit } from "playwright-core";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const resources = resolve(root, "AnkiApp/Resources");
const css = await readFile(resolve(resources, "image-occlusion.css"), "utf8");
const windowsChrome = "C:/Program Files/Google/Chrome/Application/chrome.exe";
const type = process.env.IO_BROWSER === "webkit" ? webkit : chromium;
const browser = await type.launch({
    headless: true,
    ...(type === chromium && existsSync(windowsChrome) ? { executablePath: windowsChrome } : {}),
});
const context = await browser.newContext({ viewport: { width: 390, height: 700 }, deviceScaleFactor: 3 });
const page = await context.newPage();
const errors = [];
page.on("pageerror", error => errors.push(error.message));
const image = "data:image/svg+xml;base64," + Buffer.from(
    '<svg xmlns="http://www.w3.org/2000/svg" width="400" height="200"><rect width="400" height="200" fill="white"/></svg>'
).toString("base64");
let token = 0;
const rect = (kind, left, inactive = "1") =>
    '<div class="' + kind + '" data-shape="rect" data-left="' + left
    + '" data-top=".2" data-width=".2" data-height=".3" data-occludeinactive="' + inactive + '"></div>';
function card(shapes, src = image, toggle = false) {
    return '<div style="display:none">' + shapes + '</div><div id="err"></div>'
        + '<div id="image-occlusion-container"><img src="' + src
        + '"><canvas id="image-occlusion-canvas"></canvas></div>'
        + (toggle ? '<button id="toggle">Toggle masks</button>' : "");
}
async function show(html) {
    await page.evaluate(({ html, token }) => {
        window.anki.imageOcclusion.reset();
        const root = document.querySelector(".anki-card-content");
        root.dataset.renderToken = String(token);
        root.innerHTML = html;
        window.anki.imageOcclusion.prepare();
        void window.anki.imageOcclusion.setup();
    }, { html, token: ++token });
}
async function ready() { await page.locator("#image-occlusion-container.io-ready").waitFor({ state: "visible" }); }
async function pixel(x, y) {
    return page.evaluate(({ x, y }) => {
        const c = document.getElementById("image-occlusion-canvas");
        return [...c.getContext("2d").getImageData(Math.floor(c.width * x), Math.floor(c.height * y), 1, 1).data];
    }, { x, y });
}
try {
    await page.setContent('<style>body{margin:0}.anki-card-content{width:360px}' + css
        + '#image-occlusion-container:not(.io-ready){visibility:hidden}</style><div class="anki-card-content"></div>');
    await page.evaluate(() => {
        window.ioEvents = [];
        window.webkit = { messageHandlers: { imageOcclusionState: { postMessage: m => window.ioEvents.push(m) } } };
    });
    await page.addScriptTag({ path: resolve(resources, "image-occlusion.js") });
    // Native Anki markup: the selected question mask must be opaque, others yellow.
    await show(card(rect("cloze", ".1") + rect("cloze-inactive", ".6")));
    await ready();
    assert.deepEqual(await pixel(.2, .35), [255, 142, 142, 255]);
    assert.deepEqual(await pixel(.7, .35), [255, 235, 162, 255]);
    assert.equal((await pixel(.45, .8))[3], 0);
    // Answer side: selected mask is transparent, with other masks preserved.
    await show(card(rect("cloze-highlight", ".1") + rect("cloze-inactive", ".6")));
    await ready();
    assert.equal((await pixel(.2, .35))[3], 0);
    assert.deepEqual(await pixel(.7, .35), [255, 235, 162, 255]);
    // Hide-one/guess-one cards must leave inactive regions uncovered.
    await show(card(rect("cloze", ".1") + rect("cloze-inactive", ".6", "0")));
    await ready();
    assert.equal((await pixel(.7, .35))[3], 0);
    // Anki's other supported mask shapes use the same pinned geometry code.
    await show(card('<div class="cloze" data-shape="ellipse" data-left=".1" data-top=".1" data-rx=".1" data-ry=".2"></div>'
        + '<div class="cloze" data-shape="polygon" data-left=".5" data-top=".2" data-points=".5,.2 .8,.2 .65,.7"></div>'));
    await ready();
    assert.deepEqual(await pixel(.2, .3), [255, 142, 142, 255]);
    assert.deepEqual(await pixel(.65, .4), [255, 142, 142, 255]);
    await show(card('<div class="cloze" data-shape="rect" data-left=".5" data-top=".2" data-width=".2" data-height=".3" data-angle="2500"></div>'));
    await ready();
    assert.deepEqual(await pixel(.425, .4), [255, 142, 142, 255]);
    assert.equal((await pixel(.65, .4))[3], 0);
    await show(card('<div class="cloze" data-shape="text" data-left=".1" data-top=".1" data-scale="1" data-font-size=".1" data-text="Label" data-fill="#000000"></div>'));
    await ready();
    assert.equal(await page.evaluate(() => {
        const canvas = document.getElementById("image-occlusion-canvas");
        return canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data
            .some((value, index) => index % 4 === 3 && value > 0);
    }), true);
    await show(card('<div class="cloze" data-shape="ellipse" data-left=".1" data-top=".1" data-rx=".1" data-ry=".2"></div>'));
    await ready();
    // Resizing redraws the canvas with aligned masks.
    await page.setViewportSize({ width: 600, height: 800 });
    await page.waitForTimeout(250);
    assert.deepEqual(await pixel(.2, .3), [255, 142, 142, 255]);
    // Toggle state must reset between cards in the persistent web view.
    for (let i = 0; i < 2; i++) {
        await show(card(rect("cloze-highlight", ".1") + rect("cloze-inactive", ".6"), image, true));
        await ready();
        assert.equal((await pixel(.7, .35))[3], 255);
        await page.locator("#toggle").click();
        assert.equal((await pixel(.7, .35))[3], 0);
    }
    // Missing images and malformed mask data must not reveal an unmasked image.
    await show(card(rect("cloze", ".1"), "data:image/png;base64,bad"));
    await page.locator(".io-failed").waitFor({ state: "attached" });
    assert.equal(await page.locator("#image-occlusion-container").isVisible(), false);
    await show(card(""));
    await page.locator(".io-failed").waitFor({ state: "attached" });
    assert.equal(await page.locator("#image-occlusion-container").isVisible(), false);
    // Slow images remain hidden until ready; an old card cannot complete the new one.
    await page.route("https://io.test/slow.svg", async route => {
        await new Promise(resolve => setTimeout(resolve, 300));
        await route.fulfill({ contentType: "image/svg+xml", body: '<svg xmlns="http://www.w3.org/2000/svg" width="400" height="200"/>' });
    });
    await show(card(rect("cloze", ".1"), "https://io.test/slow.svg"));
    assert.equal(await page.locator("#image-occlusion-container").isVisible(), false);
    await show(card(rect("cloze", ".6")));
    await ready();
    await page.waitForTimeout(450);
    assert.deepEqual(await pixel(.7, .35), [255, 142, 142, 255]);
    assert.equal((await pixel(.2, .35))[3], 0);
    assert.deepEqual(errors, []);
    console.log("Passed: question/answer masks, inactive modes, ellipse/polygon geometry, resize, toggle reset, missing media, malformed data, and stale/slow-image protection.");
} finally {
    await browser.close();
}
