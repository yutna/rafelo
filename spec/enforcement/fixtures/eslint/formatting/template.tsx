const amount = 12.345;
const now = new Date();

const fixed = amount[`toFixed`](2);
const optional = amount?.toFixed(2);
const number = new Intl[`NumberFormat`]("en").format(amount);
const date = new Intl[`DateTimeFormat`]("en").format(now);
const relative = new Intl[`RelativeTimeFormat`]("en").format(-1, "day");
const locale = now[`toLocaleString`]("en");
const dateText = now[`toLocaleDateString`]("en");
const timeText = now[`toLocaleTimeString`]("en");

export const values = { fixed, optional, number, date, relative, locale, dateText, timeText };
