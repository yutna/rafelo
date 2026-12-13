const amount = 12.345;
const key = "toFixed";

export const fixed = amount[`to${"Fixed"}`](2);
export const viaKey = amount[key](2);
