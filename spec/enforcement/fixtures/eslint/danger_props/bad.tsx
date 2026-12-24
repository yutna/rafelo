declare const __html: string;

const htmlProps = { dangerouslySetInnerHTML: { __html } };

export const view = <div {...htmlProps} />;
