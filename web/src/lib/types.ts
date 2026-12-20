export type Role = 'ADMIN' | 'ENGINEER'
export type CaseStatus = 'NEW' | 'ASSIGNED' | 'IN_PROGRESS' | 'SUBMITTED' | 'UNDER_REVIEW' | 'CORRECTION_REQUIRED' | 'RESUBMITTED' | 'APPROVED' | 'REJECTED' | 'CANCELLED'
export type CaseAction = 'assign' | 'start' | 'submit' | 'start_review' | 'approve' | 'request_correction' | 'reject' | 'resubmit' | 'cancel'
export type Priority = 'LOW' | 'NORMAL' | 'HIGH' | 'URGENT'

export interface Me { id: string; email: string; fullName: string; phone?: string | null; organizationId: string; role: Role; organization?: { name: string } }
export interface Brief { id: string; fullName: string; email: string }
export interface Paginated<T> { data: T[]; meta: { page: number; limit: number; total: number; totalPages: number } }

export interface CaseListItem {
  id: string; referenceNo: string; title: string; status: CaseStatus; priority: Priority; clientName?: string | null
  assignedTo?: Brief | null; assignedAt?: string | null; dueDate?: string | null; updatedAt: string; createdAt: string
  property?: { propertyType?: string | null; addressLine1?: string | null; locality?: string | null; city?: string | null; ownerName?: string | null } | null
  _count?: { attachments: number; measurements: number; reviewComments: number }
  financeCompany?: { id: string; name: string; ticketPrefix: string } | null
  applicantName?: string | null; financeReference?: string | null; loanReference?: string | null
  caseType?: CaseTypeBrief | null
}

export interface CaseTypeBrief { id: string; name: string; code: string; color: string; stages: string[]; requireStage: boolean }
export interface CaseType extends CaseTypeBrief { description?: string | null; sortOrder: number; isDefault: boolean; isActive: boolean; caseCount?: number; openCases?: number }

export interface Attachment { id: string; category: string; caption?: string | null; originalName: string; mimeType: string; sizeBytes: number; latitude?: string | null; longitude?: string | null; capturedAt?: string | null; createdAt: string; drawingId?: string | null; photoCategory?: string | null; photoSubcategory?: string | null; gpsAccuracy?: string | number | null }
export interface ReportVersion { id: string; versionNo: number; sizeBytes: number; isFinal: boolean; caseStatus: CaseStatus; createdAt: string; generatedBy?: { fullName: string } }
export interface ReviewComment { id: string; section?: string | null; comment: string; resolvedAt?: string | null; createdAt: string; author: Brief }
export interface Drawing { id: string; name: string; data: DrawingDoc; lengthUnit: 'FT' | 'M'; totalArea?: string | null; areaUnit: string; previewFileId?: string | null; updatedAt: string }
export interface DrawingDoc {
  unit: 'FT' | 'M'
  points: { id: string; x: number; y: number }[]
  segments: { id: string; a: string; b: string; length?: number | null; label?: string | null }[]
  shapes: { id: string; kind: 'boundary' | 'room' | 'section'; pointIds: string[]; closed: boolean; label?: string | null; manualArea?: number | null }[]
  annotations: { id: string; x: number; y: number; text: string }[]
}

export type Rec = Record<string, any> // eslint-disable-line @typescript-eslint/no-explicit-any

export interface CaseDetail extends CaseListItem {
  version: number; purpose?: string | null; instructions?: string | null; submittedAt?: string | null; approvedAt?: string | null
  createdBy: Brief; availableActions: CaseAction[]
  property: Rec | null; inspection: Rec | null; valuation: Rec | null
  measurements: Rec[]; drawings: Drawing[]; attachments: Attachment[]
  report?: { latestVersion: number; versions: ReportVersion[] } | null
  reviewComments: ReviewComment[]
}

export interface Engineer {
  id: string; email: string; fullName: string; phone?: string | null; isActive: boolean; lastLoginAt?: string | null; createdAt: string
  workload?: { total: number; active: number; inReview: number; approved: number }
  engineerProfile?: { employeeCode: string; designation?: string | null; qualification?: string | null; licenseNumber?: string | null; region?: string | null; address?: string | null; joinedOn?: string | null } | null
}

export interface FinanceCompany {
  id: string; name: string; displayName?: string | null; code?: string | null; ticketPrefix: string; ticketFormat: 'NAME_SEQ' | 'SEQ_ONLY'
  branchName?: string | null; contactPerson?: string | null; email?: string | null; phone?: string | null; address?: string | null; notes?: string | null
  isActive: boolean; lastTicketNo: number; openCases?: number; _count?: { cases: number; engineers?: number }
  engineers?: { id: string; fullName: string; email: string; isActive: boolean }[]
}
export interface CompanyOption { id: string; name: string; displayName?: string | null; ticketPrefix: string; ticketFormat: string; isActive: boolean }
export interface PrefixCheck { prefix: string | null; valid: boolean; available: boolean; suggested: string; alternative: string; message: string | null }
export interface EligibleEngineer { id: string; fullName: string; email: string; isActive: boolean; activeCases: number; activeCasesForCompany: number; recommended: boolean; engineerProfile?: { region?: string | null } | null }
