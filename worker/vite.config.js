import { execFileSync } from "node:child_process";
import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig } from "vite";

const revision = execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim();

export default defineConfig({
  plugins: [cloudflare()],
  define: { __SETUP_COMMIT__: JSON.stringify(revision) },
});
