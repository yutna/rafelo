import { z } from "zod";

// The CSP has no 'unsafe-eval'; Zod's eval probe would otherwise report a
// script-src violation on every page (SEC-05). JIT-less parsing is the
// supported mode under this policy. The entrypoint imports this module first,
// so an import-order change in a contract module cannot lose the setting.
z.config({ jitless: true });
