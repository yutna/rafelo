export function Ratio({ done }: { done: number }): React.JSX.Element {
  const ratio = "/" + done;
  const label = ratio;
  return <span>{label}</span>;
}
