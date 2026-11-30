import { twMerge } from "tailwind-merge/lite";
import { tv } from "tailwind-variants/lite";

export const classes = twMerge(tv({ base: "p-2" })());

export function Widget() {
  return <div className={classes} />;
}
