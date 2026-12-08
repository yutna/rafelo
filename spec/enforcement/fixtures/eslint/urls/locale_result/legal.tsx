export function Ratio({ done }: { done: number }): React.JSX.Element {
  // eslint-disable-next-line no-restricted-syntax -- FE-18 result canary, not a formatter use
  return <span>{("/" + done).toLocaleString()}</span>;
}
