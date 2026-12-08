/**
 * Photos are shrunk on the tablet before they are saved (modules/jobs/SPEC.md, "The tablet"):
 * the long side at most 2000 px, saved as JPEG. A smaller photo keeps its size (never enlarged).
 */
export const PHOTO_LONG_SIDE = 2000;
const QUALITY = 0.85;

export function shrunkSize(width: number, height: number, max = PHOTO_LONG_SIDE): { width: number; height: number } {
  const long = Math.max(width, height);
  if (long <= max) return { width, height };
  const scale = max / long;
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

export async function shrinkPhoto(file: Blob): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  try {
    const { width, height } = shrunkSize(bitmap.width, bitmap.height);
    const canvas = document.createElement("canvas");
    canvas.width = width;
    canvas.height = height;
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("No canvas on this device");
    // JPEG has no transparency: a white background, not black, under a transparent picture.
    ctx.fillStyle = "white";
    ctx.fillRect(0, 0, width, height);
    ctx.drawImage(bitmap, 0, 0, width, height);
    return await new Promise<Blob>((resolve, reject) =>
      canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("The photo couldn't be saved"))), "image/jpeg", QUALITY),
    );
  } finally {
    bitmap.close();
  }
}
