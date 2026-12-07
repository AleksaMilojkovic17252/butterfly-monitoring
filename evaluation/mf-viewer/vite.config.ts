import react from "@vitejs/plugin-react";
import { defineConfig, loadEnv } from "vite";

// The Moving Features API needs an admin credential and sends no CORS headers, so the dev server
// forwards the API calls and adds the header itself. OGC_AUTH is the same variable as for
// scripts/ogc-smoke.sh. It comes from the shell or from the .env file in this folder, is read
// here, in Node, and never reaches the browser (only VITE_ variables would).
export default defineConfig(({ mode }) => {
  // "" as the prefix: every variable, not only VITE_ ones. The shell wins over the file.
  const env = loadEnv(mode, process.cwd(), "");
  const target = env.MF_BASE || "http://localhost:8080";
  const auth = env.OGC_AUTH;

  if (!auth) {
    console.warn("OGC_AUTH is not set (.env or shell): the API will answer 401. See README.md.");
  }

  return {
    plugins: [react()],
    server: {
      // Only this computer: whoever reaches the server reads the API as an admin.
      host: "localhost",
      proxy: {
        "/api/v1/mf": {
          target,
          changeOrigin: true,
          headers: auth ? { Authorization: auth } : {},
        },
      },
    },
  };
});
