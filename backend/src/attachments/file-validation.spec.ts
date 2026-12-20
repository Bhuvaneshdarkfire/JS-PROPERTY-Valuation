import { checkUpload, safeOriginalName } from './file-validation';

const PNG = Buffer.from('89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D4944415478DA63F8FFFF3F0005FE02FEA7D6A4560000000049454E44AE426082', 'hex');
const PDF = Buffer.from('%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF');

describe('file validation', () => {
  it('accepts a real PNG as a photo', async () => expect(await checkUpload(PNG, 'EXTERIOR_PHOTO')).toEqual({ ok: true, mime: 'image/png', ext: 'png' }));
  it('accepts a PDF as a document', async () => expect((await checkUpload(PDF, 'DOCUMENT')).ok).toBe(true));
  it('rejects a PDF as a photo', async () => expect((await checkUpload(PDF, 'SITE_PHOTO')).ok).toBe(false));
  it('rejects disguised content', async () => expect((await checkUpload(Buffer.from('<script>alert(1)</script>'), 'DOCUMENT')).ok).toBe(false));
  it('rejects PDFs with JavaScript', async () => expect((await checkUpload(Buffer.from('%PDF-1.4\n<< /JavaScript (x) >>\n%%EOF'), 'DOCUMENT')).ok).toBe(false));
  it('sanitizes names', () => {
    expect(safeOriginalName('../../etc/passwd')).toBe('passwd');
    expect(safeOriginalName('C:\\a\\b"c.jpg')).toBe('b_c.jpg');
  });
});
