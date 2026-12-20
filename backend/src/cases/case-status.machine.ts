import { CaseStatus, RoleCode } from '../generated/prisma/enums';

/** Workflow actions that change a case's status. */
export type CaseAction =
  | 'assign'
  | 'start'
  | 'submit'
  | 'start_review'
  | 'approve'
  | 'request_correction'
  | 'reject'
  | 'resubmit'
  | 'cancel';

interface Transition {
  from: CaseStatus[];
  to: CaseStatus;
  roles: RoleCode[];
  commentRequired?: boolean;
}

const S = CaseStatus;

/**
 * Single source of truth for the case lifecycle:
 *   NEW → ASSIGNED → IN_PROGRESS → SUBMITTED → UNDER_REVIEW → APPROVED
 *   UNDER_REVIEW → CORRECTION_REQUIRED → RESUBMITTED → UNDER_REVIEW
 */
export const TRANSITIONS: Record<CaseAction, Transition> = {
  assign: { from: [S.NEW, S.ASSIGNED, S.IN_PROGRESS], to: S.ASSIGNED, roles: ['ADMIN'] },
  start: { from: [S.ASSIGNED], to: S.IN_PROGRESS, roles: ['ENGINEER'] },
  submit: { from: [S.IN_PROGRESS], to: S.SUBMITTED, roles: ['ENGINEER'] },
  start_review: { from: [S.SUBMITTED, S.RESUBMITTED], to: S.UNDER_REVIEW, roles: ['ADMIN'] },
  approve: { from: [S.UNDER_REVIEW], to: S.APPROVED, roles: ['ADMIN'] },
  request_correction: { from: [S.UNDER_REVIEW], to: S.CORRECTION_REQUIRED, roles: ['ADMIN'], commentRequired: true },
  reject: { from: [S.UNDER_REVIEW], to: S.REJECTED, roles: ['ADMIN'], commentRequired: true },
  resubmit: { from: [S.CORRECTION_REQUIRED], to: S.RESUBMITTED, roles: ['ENGINEER'] },
  cancel: { from: [S.NEW, S.ASSIGNED, S.IN_PROGRESS], to: S.CANCELLED, roles: ['ADMIN'], commentRequired: true },
};

/** Statuses in which the assigned engineer may edit inspection data. */
export const ENGINEER_EDITABLE: CaseStatus[] = [S.ASSIGNED, S.IN_PROGRESS, S.CORRECTION_REQUIRED];

export type TransitionCheck = { ok: true; to: CaseStatus } | { ok: false; reason: string };

export function checkTransition(action: CaseAction, from: CaseStatus, role: RoleCode, comment?: string): TransitionCheck {
  const t = TRANSITIONS[action];
  if (!t) return { ok: false, reason: `Unknown action ${action}` };
  if (!t.roles.includes(role)) return { ok: false, reason: `Role ${role} cannot perform "${action}"` };
  if (!t.from.includes(from)) return { ok: false, reason: `Cannot "${action}" a case in status ${from}` };
  if (t.commentRequired && !comment?.trim()) return { ok: false, reason: `A comment is required to "${action}"` };
  return { ok: true, to: t.to };
}

/** Actions available to a role for a case in the given status (for UI hints). */
export function availableActions(from: CaseStatus, role: RoleCode): CaseAction[] {
  return (Object.keys(TRANSITIONS) as CaseAction[]).filter((a) => {
    const t = TRANSITIONS[a];
    return t.roles.includes(role) && t.from.includes(from);
  });
}
