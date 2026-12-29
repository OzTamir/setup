import { defineConfig } from "cf/config";
import * as entrypoint from "./index.js" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "setup-tamir-sh",
    entrypoint,
    compatibilityDate: "2026-12-29",
    domains: ["setup.tamir.sh"],
    workersDev: false,
    previewUrls: false,
    observability: {
      enabled: true,
      logs: { enabled: true, invocationLogs: false },
      traces: { enabled: true, headSamplingRate: 0.01 },
    },
  },
});
