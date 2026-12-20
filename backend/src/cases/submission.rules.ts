/**
 * Minimum completeness required before an engineer may submit a case.
 * Adjust here once the client's valuation format is confirmed.
 */
export interface SubmissionSnapshot {
  property: { propertyType: string | null; addressLine1: string | null; ownerName: string | null } | null;
  inspection: { inspectedAt: Date | null; constructionType: string | null; buildingCondition: string | null; constructionStage?: string | null } | null;
  /** Set only when the case's type requires a construction stage. */
  caseType?: { name: string; requireStage: boolean } | null;
  measurementCount: number;
  photoCount: number;
}

export const MIN_PHOTOS = 1;

export function submissionProblems(s: SubmissionSnapshot): string[] {
  const p: string[] = [];
  if (!s.property?.propertyType) p.push('Property type is required');
  if (!s.property?.addressLine1) p.push('Property address is required');
  if (!s.property?.ownerName) p.push('Owner name is required');
  if (!s.inspection) p.push('Site inspection details are required');
  else {
    if (!s.inspection.inspectedAt) p.push('Inspection date is required');
    if (!s.inspection.buildingCondition) p.push('Building condition is required');
  }
  if (s.caseType?.requireStage && !s.inspection?.constructionStage) p.push(`Construction stage is required for ${s.caseType.name}`);
  if (s.measurementCount < 1) p.push('At least one measurement is required');
  if (s.photoCount < MIN_PHOTOS) p.push(`At least ${MIN_PHOTOS} property photograph is required`);
  return p;
}
