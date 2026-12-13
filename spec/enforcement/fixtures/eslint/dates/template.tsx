const now = new Date();
const db = { getDate: () => 1 };

export const year = now[`getFullYear`]();
export const utcYear = now[`getUTCFullYear`]();
export const month = now[`getMonth`]();
export const day = now[`getDate`]();
export const optional = now?.getMonth();
export const unrelated = db.getDate();
