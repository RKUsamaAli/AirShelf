import { readFileSync } from 'node:fs'
import { defineConfig } from 'vite'
import preact from '@preact/preset-vite'

// The build goes straight into the iOS app's bundled resources, so the app
// always ships the current client. `npm run dev` proxies the API to a local
// gallerybeam-dev server (see docs/DEVELOPMENT.md).
const api = process.env.GALLERYBEAM_API ?? 'http://127.0.0.1:8090'

const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8'))

export default defineConfig({
  plugins: [preact()],
  define: { __APP_VERSION__: JSON.stringify(pkg.version) },
  build: {
    outDir: '../ios/Gallerybeam/WebClient',
    emptyOutDir: true,
    target: 'es2019',
    assetsInlineLimit: 0,
    reportCompressedSize: true,
  },
  server: {
    proxy: Object.fromEntries(['/api', '/thumb', '/image', '/video', '/download'].map((p) => [p, api])),
  },
})
