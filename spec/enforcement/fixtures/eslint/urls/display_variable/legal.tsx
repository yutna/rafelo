export function Ratio({ done }: { done: number }): React.JSX.Element {
  const ratio = "/" + done;
  return <span>{ratio}</span>;
}
