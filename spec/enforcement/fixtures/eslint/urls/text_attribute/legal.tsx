export function Badge({ n }: { n: number }): React.JSX.Element {
  return <span title={`/${n}`} />;
}
