import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';

// Built into web/dist, which the server carries inside it (src/web.rs).
// `npm run dev` serves the pages here and sends /api to a server running
// on port 28740.
export default defineConfig({
  plugins: [svelte()],
  // The password checker's dictionaries are one big chunk, loaded only
  // when someone types a password (lib/password-strength.js).
  build: { outDir: 'dist', emptyOutDir: true, chunkSizeWarningLimit: 1600 },
  server: { proxy: { '/api': 'http://localhost:28740' } },
});
