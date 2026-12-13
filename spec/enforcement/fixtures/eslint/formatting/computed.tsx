const now = new Date();
const amount = 12.345;

const clock = now["toLocaleTimeString"]("en");
const date = now["toLocaleDateString"]("en");
const text = now["toLocaleString"]("en");
const money = amount["toFixed"](2);
const number = new Intl["NumberFormat"]("en").format(amount);

export const values = { clock, date, money, number, text };
