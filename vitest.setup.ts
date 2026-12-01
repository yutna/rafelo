import "@testing-library/jest-dom/vitest";
import { cleanup, configure } from "@testing-library/react";
import { afterEach } from "vitest";

// Lazy design-system components (the chart, the data table, the date picker)
// resolve their chunk on first use; on a cold CI worker that can take longer
// than the 1 s default and flake active waiters (#1480). The wait only bounds
// how long a query retries; an assertion that never becomes true still fails.
configure({ asyncUtilTimeout: 5_000 });

afterEach(() => cleanup());
