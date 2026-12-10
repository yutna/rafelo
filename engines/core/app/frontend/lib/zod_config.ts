import { z } from "zod";

// The CSP has no 'unsafe-eval'; Zod's eval probe would otherwise report a
// script-src violation on every page (SEC-05). JIT-less parsing is the
// supported mode under this policy. The core contracts module
// (contracts/page_props.schema.ts) imports this first, so every contract
// schema parses with the setting; the app entrypoint import is only the
// earliest browser import.
z.config({ jitless: true });
