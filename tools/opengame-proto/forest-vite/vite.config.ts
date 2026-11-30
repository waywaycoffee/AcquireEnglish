import { defineConfig } from 'vite';

export default defineConfig({
  server: { port: 5178, host: true },
  preview: { port: 5178, host: true },
  optimizeDeps: {
    exclude: ['@dimforge/rapier2d-compat'],
  },
});
