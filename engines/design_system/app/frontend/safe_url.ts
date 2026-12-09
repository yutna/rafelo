import { z } from "zod";

// FE-18: http(s) and the two contact schemes. Every other scheme stays unsafe.
const SAFE_PROTOCOLS = new Set(["https:", "http:", "mailto:", "tel:"]);

export function isSafeUrl(value: unknown): value is string {
  if (typeof value !== "string" || value.length === 0) return false;
  if (value !== value.trim()) return false;
  if (/[\\\u0000-\u001f\u007f]/.test(value)) return false;

  if (value.startsWith("/")) return value.startsWith("/") && !value.startsWith("//");

  try {
    const url = new URL(value);
    return SAFE_PROTOCOLS.has(url.protocol);
  } catch {
    return false;
  }
}

export function isAppPath(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.startsWith("/") &&
    !value.startsWith("//") &&
    !/[\\\u0000-\u001f\u007f]/.test(value)
  );
}

export const hrefSchema = z.string().refine(isSafeUrl, "must be a safe URL");
export type Href = z.infer<typeof hrefSchema>;
