// The wasm-pack glue exports an async `init` that fetches and instantiates the
// .wasm binary. Every export is unusable until that resolves, so the app awaits
// this one promise instead of each caller remembering to.
import init, * as kit from 'timbre_kit'

export type Kit = typeof kit

export const wasmReady: Promise<Kit> = init().then(() => kit)
