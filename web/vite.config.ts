/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig } from 'vite'
import pkg from './package.json' with { type: 'json' }

export default defineConfig({
  plugins: [react(), tailwindcss()],
  define: { __APP_VERSION__: JSON.stringify(pkg.version) },
  server: {
    port: 5173,
    allowedHosts: ['dev.dpbtechnologies.tech'],
    // Dev convenience: proxy API calls so the browser talks to one origin.
    proxy: { '/api': { target: process.env.VITE_DEV_API_PROXY ?? 'http://localhost:3000', changeOrigin: true } },
  },
  test: { environment: 'jsdom', setupFiles: ['./src/test-setup.ts'], css: false },
})
