import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import wasm from 'vite-plugin-wasm'
import topLevelAwait from 'vite-plugin-top-level-await'
import tailwindcss from '@tailwindcss/vite'

// The web app is a pure Phoenix client. In dev it runs on :5173 and proxies
// /api/* + /healthz to the Phoenix API on :4010, so the browser only ever
// talks to one origin and no CORS is involved.
export default defineConfig({
  plugins: [react(), tailwindcss(), wasm(), topLevelAwait()],
  build: {
    // WASM glue uses top-level await; keep esbuild from down-leveling it.
    target: 'esnext',
    // Vite inlines small assets as data: URLs. The AudioWorklet module must
    // stay a real file: browsers load worklets by URL and some refuse data:.
    assetsInlineLimit: (file) => (file.endsWith('recorder-worklet.js') ? false : undefined),
  },
  server: {
    port: 5173,
    proxy: {
      '/api': { target: 'http://localhost:4010', changeOrigin: true },
      '/healthz': { target: 'http://localhost:4010', changeOrigin: true },
      '/socket': { target: 'ws://localhost:4010', ws: true },
    },
  },
})
