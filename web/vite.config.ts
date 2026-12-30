import { defineConfig, loadEnv } from 'vite';
import { svelte, vitePreprocess } from '@sveltejs/vite-plugin-svelte';

// No svelte.config.js on purpose: the project is TypeScript-only, so the
// Svelte options live here instead of in a .js config file.
export default defineConfig(({ mode }) => {
  // The dev server runs inside the `node` container, where `localhost` is the
  // container itself — not the machine. API_TARGET lets you point the proxy at
  // wherever the Rust observer actually is (see README).
  const env = loadEnv(mode, '.', '');
  const target = env['API_TARGET'] || 'http://localhost:8080';

  return {
    plugins: [
      svelte({
        preprocess: vitePreprocess(),
        compilerOptions: { runes: true },
      }),
    ],
    server: {
      host: '0.0.0.0',
      port: 5173,
      strictPort: true,
      // The Rust observer serves the API in production too, so the page only
      // ever uses same-origin /api and /ws paths.
      proxy: {
        '/api': { target, changeOrigin: true },
        '/ws': { target, changeOrigin: true, ws: true },
      },
    },
    build: {
      outDir: 'dist',
      emptyOutDir: true,
      target: 'es2022',
    },
  };
});
