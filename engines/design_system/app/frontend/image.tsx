import { isAppPath, isSafeUrl } from "./safe_url";

type ImageProps = {
  src: string;
  alt: string;
  className?: string;
};

// FE-18: an image source is http(s) or an app-relative path; the contact
// schemes isSafeUrl accepts for links are not image sources.
function isImageSrc(value: string): boolean {
  if (isAppPath(value)) return true;
  if (!isSafeUrl(value)) return false;

  try {
    const url = new URL(value);
    return url.protocol === "https:" || url.protocol === "http:";
  } catch {
    return false;
  }
}

export function Image({ src, alt, className }: ImageProps) {
  return isImageSrc(src) ? <img src={src} alt={alt} className={className} /> : null;
}
