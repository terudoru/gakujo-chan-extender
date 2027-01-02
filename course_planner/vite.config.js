import { defineConfig } from "vite";
export default defineConfig({
  base: "./",
  build: {
    assetsDir: "",
    license: { fileName: "licenses.md" },
    rollupOptions: {
      output: {
        entryFileNames: "planner.js",
        assetFileNames: "[name][extname]",
      },
    },
  },
});
