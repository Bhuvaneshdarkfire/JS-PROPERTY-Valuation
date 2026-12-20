import { applicantSegment, formatTicket, normalizePrefix, prefixCandidates, suggestPrefix } from './ticket';

describe('ticket rules', () => {
  it('suggests the first two letters, then alternatives on conflict', () => {
    expect(suggestPrefix('Bajaj Finance', new Set())).toEqual({ suggested: 'BA', alternative: 'BF' });
    expect(suggestPrefix('Bajaj Finance', new Set(['BA']))).toEqual({ suggested: 'BF', alternative: 'BJ' });
    expect(suggestPrefix('HDFC', new Set(['HD']))).toEqual({ suggested: 'HF', alternative: 'HC' });
    const many = new Set(prefixCandidates('Axis Bank').slice(0, 10));
    expect(suggestPrefix('Axis Bank', many).suggested).not.toBeNull();
  });

  it('normalises prefixes', () => {
    expect(normalizePrefix(' ba-1 ')).toBe('BA1');
  });

  it('builds the applicant segment safely', () => {
    expect(applicantSegment('Ramesh Kumar')).toBe('RAMESHKUMAR');
    expect(applicantSegment("O'Brien & Sons / Ltd")).toBe('OBRIENSONSLTD');
    expect(applicantSegment('José Ñúñez')).toBe('JOSENUNEZ');
    expect(applicantSegment('ராமேஷ்')).toBe('');
    expect(applicantSegment('A'.repeat(50))).toHaveLength(20);
    expect(applicantSegment('../../etc/passwd')).toBe('ETCPASSWD');
  });

  it('formats tickets', () => {
    expect(formatTicket('BA', 'NAME_SEQ', 1, 'Ramesh')).toBe('BA-RAMESH-000001');
    expect(formatTicket('BA', 'SEQ_ONLY', 42, 'Ramesh')).toBe('BA-000042');
    expect(formatTicket('BA', 'NAME_SEQ', 7, 'ராமேஷ்')).toBe('BA-000007');
    expect(formatTicket('HDF', 'NAME_SEQ', 1234567, 'X')).toBe('HDF-X-1234567');
    expect(() => formatTicket('BA', 'SEQ_ONLY', 0)).toThrow();
  });
});
