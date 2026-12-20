import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/utils/format.dart';
import '../attachments/photo_model.dart';

/// Section completeness used on the case hub, case cards and the review screen.
class CaseProgress {
  CaseProgress(WorkingCase c)
      : property = c.property['propertyType'] != null && c.property['addressLine1'] != null,
        owner = c.property['ownerName'] != null,
        inspection = c.inspection['inspectedAt'] != null && c.inspection['buildingCondition'] != null && (!(c.caseType?.requireStage ?? false) || c.inspection['constructionStage'] != null),
        valuation = c.valuation.isNotEmpty && c.valuation.keys.any((k) => !k.startsWith('_') && !const ['id', 'caseId', 'organizationId', 'version', 'createdAt', 'updatedAt', 'extra'].contains(k) && c.valuation[k] != null),
        measurements = c.measurements.length,
        drawings = c.drawings.length,
        photos = c.photos.length + c.uploads.where((u) => u.category.endsWith('_PHOTO')).length,
        pendingPhotos = c.uploads.where((u) => u.category.endsWith('_PHOTO') && u.state != 'done').length,
        documents = c.documents.length + c.uploads.where((u) => u.category == 'DOCUMENT').length,
        missingPhotoCategories = c.photoRequirements.isEmpty ? const [] : photoSummary(photoItems(c), c.photoRequirements).missing.map((m) => m.label).toList();

  final bool property, owner, inspection, valuation;
  final int measurements, drawings, photos, pendingPhotos, documents;

  /// Categories still short of an admin-configured minimum (only for cases the rule applies to).
  final List<String> missingPhotoCategories;
  bool get photosComplete => photos > 0 && missingPhotoCategories.isEmpty;

  /// Everything the server's completeness check requires before submission.
  bool get readyToSubmit => property && owner && inspection && measurements > 0 && photosComplete;
}

enum SectionState { done, required, optional, reviewer, next, locked }

/// One row of the 9-step inspection checklist.
class CaseSection {
  const CaseSection(this.number, this.key, this.title, this.icon, this.route, this.state, this.subtitle);
  final int number;
  final String key; // matches review-comment section keys
  final String title;
  final IconData icon;
  final String route;
  final SectionState state;
  final String subtitle;
  bool get done => state == SectionState.done;
}

const _submittedStates = ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED', 'APPROVED'];

/// The ordered checklist for a case, with honest states:
/// required sections that are missing are flagged, optional ones are not,
/// and sections a reviewer commented on are highlighted.
List<CaseSection> caseSections(WorkingCase c) {
  final p = CaseProgress(c);
  final base = '/case/${c.id}';
  final commented = {
    for (final r in (c.snapshot['reviewComments'] as List? ?? const []))
      if (r is Map && r['resolvedAt'] == null && r['section'] != null) r['section'].toString(),
  };
  String sync(Map<String, dynamic> m) => switch (m['_state']) { 'pending' => 'Waiting to send', 'failed' => 'Not sent', 'conflict' => 'Office changed this', _ => 'Sent' };

  SectionState st(String key, bool done, {required bool required}) {
    if (commented.contains(key) && c.status == 'CORRECTION_REQUIRED') return SectionState.reviewer;
    if (done) return SectionState.done;
    return required ? SectionState.required : SectionState.optional;
  }

  final docRefs = (c.property['documentRefs'] as List? ?? const []).length;
  final rows = <CaseSection>[
    CaseSection(1, 'property', 'Property Information', Icons.home_work_outlined, '$base/property', st('property', p.property, required: true),
        p.property ? 'Completed · ${sync(c.property)}' : 'Required · type, address, survey no.'),
    CaseSection(2, 'owner', 'Owner & Document Details', Icons.badge_outlined, '$base/owner', st('owner', p.owner, required: true),
        p.owner ? (docRefs == 0 ? 'Completed' : 'Completed · $docRefs document ref${docRefs == 1 ? '' : 's'}') : 'Required · owner and deed references'),
    CaseSection(3, 'inspection', 'Site Inspection', Icons.fact_check_outlined, '$base/inspection', st('inspection', p.inspection, required: true),
        p.inspection ? 'Completed${c.inspection['siteLatitude'] != null ? ' · GPS captured' : ''}' : 'Required · date, condition, construction'),
    CaseSection(4, 'valuation', 'Valuation Details', Icons.currency_rupee, '$base/valuation', st('valuation', p.valuation, required: false),
        p.valuation ? 'Entered · ${sync(c.valuation)}' : 'Optional · rates and values you enter'),
    CaseSection(5, 'measurements', 'Measurements', Icons.straighten, '$base/measurements', st('measurements', p.measurements > 0, required: true),
        p.measurements > 0 ? '${p.measurements} recorded' : 'Required · at least one measurement'),
    CaseSection(6, 'drawings', 'Property Drawing', Icons.architecture, '$base/drawings', st('drawings', p.drawings > 0, required: false),
        p.drawings > 0 ? '${p.drawings} drawing${p.drawings == 1 ? '' : 's'}' : 'Recommended · floor plan or site sketch'),
    CaseSection(7, 'photos', 'Site Photographs', Icons.photo_library_outlined, '$base/photos', st('photos', p.photosComplete, required: true),
        p.photos == 0
            ? 'Required · at least one photo'
            : p.missingPhotoCategories.isNotEmpty
                ? 'Still needed: ${p.missingPhotoCategories.join(', ')}'
                : '${p.photos} captured${p.pendingPhotos > 0 ? ' · ${p.pendingPhotos} pending upload' : ''}'),
    CaseSection(8, 'documents', 'Supporting Documents', Icons.description_outlined, '$base/documents', st('documents', p.documents > 0, required: false),
        p.documents > 0 ? '${p.documents} file${p.documents == 1 ? '' : 's'} attached' : 'Optional · deeds, tax receipts'),
    CaseSection(9, 'location', 'Property Location', Icons.share_location_outlined, '$base/location', st('location', c.propertyLocation != null, required: false),
        c.propertyLocation == null
            ? 'Recommended · confirm GPS location on site'
            : '${c.propertyLocation!['type'] == 'MANUAL_CORRECTION' ? 'Corrected on map' : 'Confirmed on site'}${c.propertyLocation!['_local'] == true ? ' · pending sync' : ''}'),
  ];

  final submitted = _submittedStates.contains(c.status);
  rows.add(CaseSection(
    10,
    'review',
    c.status == 'CORRECTION_REQUIRED' ? 'Review & Resubmit' : 'Review & Submit',
    Icons.task_alt,
    '$base/review',
    submitted ? SectionState.done : (p.readyToSubmit && c.editable ? SectionState.next : SectionState.locked),
    submitted
        ? '${StatusLabel.of(c.status)} ${fmtDate(c.snapshot[c.status == 'APPROVED' ? 'approvedAt' : 'submittedAt'] ?? c.snapshot['updatedAt'])}'
        : !c.editable
            ? 'Not available in this status'
            : p.readyToSubmit
                ? 'Ready to ${c.status == 'CORRECTION_REQUIRED' ? 'resubmit' : 'submit'}'
                : 'Complete the required sections first',
  ));

  // Highlight the next thing to do: a reviewer-flagged section, else the first missing required one.
  if (c.editable && !submitted) {
    final target = rows.indexWhere((r) => r.state == SectionState.reviewer);
    final i = target >= 0 ? -1 : rows.indexWhere((r) => r.state == SectionState.required);
    if (i >= 0) {
      final r = rows[i];
      rows[i] = CaseSection(r.number, r.key, r.title, r.icon, r.route, SectionState.next, r.subtitle);
    }
  }
  return rows;
}

/// Sections counted as complete for the "x / 9" progress figure.
int completedSections(List<CaseSection> s) => s.where((x) => x.done).length;

/// The section the primary "Continue" button opens.
CaseSection? nextSection(List<CaseSection> s) =>
    s.where((x) => x.state == SectionState.reviewer).firstOrNull ?? s.where((x) => x.state == SectionState.next).firstOrNull;

/// Most recent on-device save for a case, if any local edits exist.
DateTime? lastLocalSave(WorkingCase c) =>
    c.records.isEmpty ? null : c.records.map((r) => r.updatedAt).reduce((a, b) => a.isAfter(b) ? a : b);

class StatusLabel {
  static String of(String s) => switch (s) {
        'SUBMITTED' => 'Submitted',
        'RESUBMITTED' => 'Resubmitted',
        'UNDER_REVIEW' => 'Under review since',
        'APPROVED' => 'Approved',
        _ => humanize(s),
      };
}
