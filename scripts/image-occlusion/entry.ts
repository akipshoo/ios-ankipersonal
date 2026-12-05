import { imageOcclusionAPI } from "../../anki-upstream/ts/routes/image-occlusion/review";

// Card HTML is replaced without recreating the web view. Scope setup to the
// current card so a slow image from the previous card cannot reveal this one.
let generation = 0;
let lastOptions: unknown;
let resizeTimer: ReturnType<typeof setTimeout>;
function notify(state: string, token: string | undefined) {
    (globalThis as any).webkit?.messageHandlers?.imageOcclusionState?.postMessage({ state, token });
}
const api = {
    ...imageOcclusionAPI,
    prepare() {
        generation++;
        const container = document.getElementById("image-occlusion-container");
        if (container) {
            container.classList.add("io-pending");
            container.classList.remove("io-ready", "io-failed");
        }
    },
    async setup(options?: any) {
        lastOptions = options;
        const current = ++generation;
        const container = document.getElementById("image-occlusion-container");
        const canvas = document.getElementById("image-occlusion-canvas");
        if (!container || !canvas) return;
        const token = document.querySelector<HTMLElement>(".anki-card-content")?.dataset.renderToken;
        notify("pending", token);
        container.classList.add("io-pending");
        container.classList.remove("io-ready", "io-failed");
        const fail = () => {
            if (current !== generation || !container.isConnected) return;
            container.classList.remove("io-pending", "io-ready");
            container.classList.add("io-failed");
            notify("failed", token);
            const error = document.getElementById("err");
            if (error) error.textContent = "Unable to draw image masks. Finish media sync, then retry this card.";
        };
        const timeout = setTimeout(fail, 15000);
        try {
            const image = container.querySelector<HTMLImageElement>("img");
            if (!image) { clearTimeout(timeout); fail(); return; }
            if (!image.complete) {
                await new Promise<void>(resolve => {
                    image.addEventListener("load", () => resolve(), { once: true });
                    image.addEventListener("error", () => resolve(), { once: true });
                });
            }
            if (current !== generation || !container.isConnected) { clearTimeout(timeout); return; }
            if (!image.naturalWidth || !image.naturalHeight) { clearTimeout(timeout); fail(); return; }
            await imageOcclusionAPI.setup({
                ...options,
                onDidDrawShapes(data: any, context: CanvasRenderingContext2D) {
                    if (current !== generation || !container.isConnected) return;
                    clearTimeout(timeout);
                    if (!data.activeShapes.length && !data.inactiveShapes.length && !data.highlightShapes.length) {
                        fail();
                        return;
                    }
                    container.classList.remove("io-pending", "io-failed");
                    container.classList.add("io-ready");
                    const error = document.getElementById("err");
                    if (error) error.textContent = "";
                    notify("ready", token);
                    options?.onDidDrawShapes?.(data, context);
                },
            });
        } catch {
            clearTimeout(timeout);
            fail();
        }
    },
    reset() {
        generation++;
    },
};
const global = globalThis as any;
global.anki = global.anki || {};
global.anki.imageOcclusion = api;
global.anki.setupImageCloze = api.setup;
// Upstream installs its resize listener on page load, which does not fire again
// when the persistent viewer replaces a card.
window.addEventListener("resize", () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
        if (document.getElementById("image-occlusion-container")) void api.setup(lastOptions);
    }, 100);
});
