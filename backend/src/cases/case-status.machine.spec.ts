import { availableActions, checkTransition } from './case-status.machine';

describe('case status machine', () => {
  it('follows the happy path', () => {
    expect(checkTransition('assign', 'NEW', 'ADMIN')).toEqual({ ok: true, to: 'ASSIGNED' });
    expect(checkTransition('start', 'ASSIGNED', 'ENGINEER')).toEqual({ ok: true, to: 'IN_PROGRESS' });
    expect(checkTransition('submit', 'IN_PROGRESS', 'ENGINEER')).toEqual({ ok: true, to: 'SUBMITTED' });
    expect(checkTransition('start_review', 'SUBMITTED', 'ADMIN')).toEqual({ ok: true, to: 'UNDER_REVIEW' });
    expect(checkTransition('approve', 'UNDER_REVIEW', 'ADMIN')).toEqual({ ok: true, to: 'APPROVED' });
  });

  it('supports the correction loop', () => {
    expect(checkTransition('request_correction', 'UNDER_REVIEW', 'ADMIN', 'Fix plot size')).toEqual({ ok: true, to: 'CORRECTION_REQUIRED' });
    expect(checkTransition('resubmit', 'CORRECTION_REQUIRED', 'ENGINEER')).toEqual({ ok: true, to: 'RESUBMITTED' });
    expect(checkTransition('start_review', 'RESUBMITTED', 'ADMIN')).toEqual({ ok: true, to: 'UNDER_REVIEW' });
  });

  it('requires comments for correction, rejection and cancellation', () => {
    expect(checkTransition('request_correction', 'UNDER_REVIEW', 'ADMIN', '  ').ok).toBe(false);
    expect(checkTransition('reject', 'UNDER_REVIEW', 'ADMIN').ok).toBe(false);
    expect(checkTransition('cancel', 'NEW', 'ADMIN').ok).toBe(false);
  });

  it('enforces roles', () => {
    expect(checkTransition('approve', 'UNDER_REVIEW', 'ENGINEER').ok).toBe(false);
    expect(checkTransition('submit', 'IN_PROGRESS', 'ADMIN').ok).toBe(false);
  });

  it('rejects invalid source states', () => {
    expect(checkTransition('approve', 'SUBMITTED', 'ADMIN').ok).toBe(false);
    expect(checkTransition('submit', 'APPROVED', 'ENGINEER').ok).toBe(false);
    expect(checkTransition('assign', 'APPROVED', 'ADMIN').ok).toBe(false);
  });

  it('lists available actions', () => {
    expect(availableActions('UNDER_REVIEW', 'ADMIN').sort()).toEqual(['approve', 'reject', 'request_correction']);
    expect(availableActions('IN_PROGRESS', 'ENGINEER')).toEqual(['submit']);
  });
});
