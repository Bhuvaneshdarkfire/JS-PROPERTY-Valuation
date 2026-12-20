import { lastNDays } from './dashboard.service';

describe('lastNDays', () => {
  it('ends on today in the business time zone', () => {
    // 20:00 UTC on 18 Dec is already 19 Dec in India.
    const days = lastNDays(30, 'Asia/Kolkata', new Date('2026-12-18T20:00:00Z'));
    expect(days).toHaveLength(30);
    expect(days[29]).toBe('2026-12-19');
    expect(days[0]).toBe('2026-11-20');
    expect(lastNDays(1, 'UTC', new Date('2026-12-18T20:00:00Z'))).toEqual(['2026-12-18']);
  });

  it('crosses month and year boundaries', () => {
    expect(lastNDays(3, 'UTC', new Date('2027-01-01T05:00:00Z'))).toEqual(['2026-12-30', '2026-12-31', '2027-01-01']);
  });
});
