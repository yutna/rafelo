export function Logo({ name, label }: { name: string; label: string }) {
  return <img src={`/assets/${name}.svg`} alt={label} />;
}
