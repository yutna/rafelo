const now = new Date();
const amount = 12.345;

export const formatted = new Intl.DateTimeFormat("en").format(now);
export const money = amount.toFixed(2);
export const number = new Intl.NumberFormat("en").format(amount);
export const local = amount.toLocaleString("en");
export const localDate = now.toLocaleDateString("en");
export const localTime = now.toLocaleTimeString("en");
export const year = now.getFullYear();
