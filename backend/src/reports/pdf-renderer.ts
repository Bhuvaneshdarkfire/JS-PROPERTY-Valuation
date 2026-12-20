// pdfmake's server entry exports the printer constructor as module.exports.
// eslint-disable-next-line @typescript-eslint/no-require-imports
const PdfPrinter = require('pdfmake') as new (fonts: Record<string, Record<string, Buffer>>) => { createPdfKitDocument(def: unknown): NodeJS.ReadableStream & { end(): void } };

// Roboto ships inside pdfmake (vfs_fonts); no external font files are needed.
// eslint-disable-next-line @typescript-eslint/no-require-imports
const vfs: Record<string, string> = require('pdfmake/build/vfs_fonts');
const font = (f: string) => Buffer.from(vfs[f], 'base64');

const printer = new PdfPrinter({
  Roboto: { normal: font('Roboto-Regular.ttf'), bold: font('Roboto-Medium.ttf'), italics: font('Roboto-Italic.ttf'), bolditalics: font('Roboto-MediumItalic.ttf') },
});

export function renderPdf(definition: any): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const doc = printer.createPdfKitDocument(definition);
    const chunks: Buffer[] = [];
    doc.on('data', (c: Buffer) => chunks.push(c));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
    doc.end();
  });
}

// Same pdfkit build that pdfmake embeds with, so the check matches rendering.
// eslint-disable-next-line @typescript-eslint/no-require-imports
const PDFDocument = require('@foliojs-fork/pdfkit') as new () => { openImage(src: Buffer): unknown };

/** True when pdfkit can embed the image; corrupt or unsupported files are left out of reports. */
export function isEmbeddableImage(data: Buffer): boolean {
  try {
    new PDFDocument().openImage(data);
    return true;
  } catch {
    return false;
  }
}
