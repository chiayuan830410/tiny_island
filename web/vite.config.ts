import { defineConfig } from 'vite';
import { svelte, vitePreprocess } from '@sveltejs/vite-plugin-svelte';

// No svelte.config.js on purpose: the project is TypeScript-only, so the
// Svelte options live here instead of in a .js config file.
export default defineConfig({
  plugins: [
    svelte({
      preprocess: vitePreprocess(),
      compilerOptions: { runes: true },
    }),
  ],
  server: {
    host: '0.0.0.0',
    port: 5173,
    // The Rust observer serves the API; in dev we proxy to it so that the page
    // can keep using same-origin /api and /ws paths.
    proxy: {
      '/api': { target: 'http://localhost:8080', changeOrigin: true },
      '/ws': { target: 'ws://localhost:8080', ws: true },
    },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    target: 'es2022',
  },
});
