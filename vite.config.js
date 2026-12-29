import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// relative paths so the site works under https://user.github.io/repo/
export default defineConfig({ base: './', plugins: [react()] });
