const now = new Date();
const amount = 12.345;

export const fixed = amount.toFixed(2);
export const computedFixed = amount["toFixed"](2);
export const templateFixed = amount[`toFixed`](2);
export const optionalFixed = amount?.toFixed(2);
export const number = new Intl.NumberFormat("en").format(amount);
export const date = new Intl.DateTimeFormat("en").format(now);
export const relative = new Intl.RelativeTimeFormat("en").format(-1, "day");
export const computedNumber = new Intl["NumberFormat"]("en").format(amount);
export const templateDate = new Intl[`DateTimeFormat`]("en").format(now);
export const local = amount.toLocaleString("en");
export const localDate = now.toLocaleDateString("en");
export const localTime = now.toLocaleTimeString("en");
export const computedLocal = now["toLocaleString"]("en");
export const templateLocal = now[`toLocaleDateString`]("en");
