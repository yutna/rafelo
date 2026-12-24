declare const __html: string;

export const htmlProps = { dangerouslySetInnerHTML: { __html } };

const props: { dangerouslySetInnerHTML?: { __html: string } } = {};
props.dangerouslySetInnerHTML = { __html };
