import { defineConfig } from 'vite'
import preact from '@preact/preset-vite'

// The build goes straight into the iOS app's bundled resources, so the app
// always ships the current client. `npm run dev` proxies the API to a local
// airshelf-dev server (see docs/DEVELOPMENT.md).
const api = process.env.AIRSHELF_API ?? 'http://127.0.0.1:8090'

export default defineConfig({
  plugins: [preact()],
  build: {
    outDir: '../ios/AirShelf/WebClient',
    emptyOutDir: true,
    target: 'es2019',
    assetsInlineLimit: 0,
    reportCompressedSize: true,
  },
  server: {
    proxy: Object.fromEntries(['/api', '/thumb', '/image', '/video', '/download'].map((p) => [p, api])),
  },
})
