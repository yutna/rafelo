export function Icon({ id }: { id: string }): React.JSX.Element {
  return (
    <svg>
      <use xlink:href={`/icons/${id}`} />
    </svg>
  );
}
