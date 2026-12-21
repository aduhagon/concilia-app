import { defineConfig, globalIgnores } from "eslint/config"
import nextVitals from "eslint-config-next/core-web-vitals"
import nextTypescript from "eslint-config-next/typescript"

// Initial migration to ESLint 9 flat configuration.
// Do not suppress findings across the codebase. Full lint remains an independent quality gate.
export default defineConfig([
  ...nextVitals,
  ...nextTypescript,
  globalIgnores([".next/**","out/**","build/**","next-env.d.ts","coverage/**"]),
])
