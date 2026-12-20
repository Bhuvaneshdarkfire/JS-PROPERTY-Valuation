/**
 * Ticket ID rules for finance-company cases.
 *   NAME_SEQ: <PREFIX>-<APPLICANT>-<6-digit seq>   e.g. BA-RAMESHKUMAR-000001
 *   SEQ_ONLY: <PREFIX>-<6-digit seq>               e.g. BA-000001 (privacy format)
 * The sequence comes from an atomic per-company counter (see FinanceCompaniesService.issueTicket);
 * once issued, a ticket ID is stored on the case and never recomputed.
 */
export const PREFIX_PATTERN = /^[A-Z][A-Z0-9]{1,3}$/;
export const SEQ_DIGITS = 6;
const APPLICANT_MAX = 20;

export function normalizePrefix(raw: string): string {
  return (raw ?? '').normalize('NFKD').toUpperCase().replace(/[^A-Z0-9]/g, '');
}

const letters = (name: string) => (name ?? '').normalize('NFKD').toUpperCase().replace(/[^A-Z0-9 ]/g, ' ').trim().split(/\s+/).filter(Boolean);

/** Candidate prefixes for a company name, best first: first two letters, then initials, then other letter pairs, then numbered. */
export function prefixCandidates(name: string): string[] {
  const words = letters(name).filter((w) => /^[A-Z]/.test(w));
  const joined = words.join('');
  const out: string[] = [];
  const add = (p: string) => { if (PREFIX_PATTERN.test(p) && !out.includes(p)) out.push(p); };
  if (joined.length >= 2) add(joined.slice(0, 2));
  if (words.length >= 2) add(words[0][0] + words[1][0]);
  if (words.length >= 3) add(words[0][0] + words[1][0] + words[2][0]);
  for (let i = 2; i < Math.min(joined.length, 8); i++) add(joined[0] + joined[i]);
  if (joined.length >= 3) add(joined.slice(0, 3));
  const base = joined.slice(0, 2) || 'FC';
  for (let n = 1; n <= 99 && out.length < 40; n++) add(`${base}${n}`);
  return out;
}

/** First candidate not in `taken`, plus a second free one to offer as an alternative. */
export function suggestPrefix(name: string, taken: Set<string>) {
  const free = prefixCandidates(name).filter((p) => !taken.has(p));
  return { suggested: free[0] ?? null, alternative: free[1] ?? null };
}

/** Applicant segment: ASCII letters/digits only, at most 20 chars. Empty when nothing usable remains. */
export function applicantSegment(name: string | null | undefined): string {
  return letters(name ?? '').join('').replace(/[^A-Z0-9]/g, '').slice(0, APPLICANT_MAX);
}

export function formatTicket(prefix: string, format: 'NAME_SEQ' | 'SEQ_ONLY', seq: number, applicantName?: string | null): string {
  if (!Number.isInteger(seq) || seq < 1) throw new Error('ticket sequence must be a positive integer');
  const num = String(seq).padStart(SEQ_DIGITS, '0');
  const who = format === 'NAME_SEQ' ? applicantSegment(applicantName) : '';
  return who ? `${prefix}-${who}-${num}` : `${prefix}-${num}`;
}
