const now = new Date();
const amount = 12.345;

export const round = amount.toFixed;
export const locale = now.toLocaleString;

export const values = { locale, round };
