/**
 * Configurable option lists for inspection forms. Served to clients via
 * GET /api/v1/config/form-definitions and used for server-side validation.
 * Confirm and adjust these against the client's valuation format.
 */
export const FORM_DEFINITIONS = {
  version: 1,
  propertyTypes: ['Independent House', 'Apartment', 'Villa', 'Vacant Plot', 'Commercial', 'Industrial', 'Agricultural Land', 'Mixed Use', 'Other'],
  ownershipTypes: ['Freehold', 'Leasehold', 'Joint', 'Company', 'Trust', 'Other'],
  documentTypes: ['Sale Deed', 'Patta', 'Chitta', 'Encumbrance Certificate', 'Approved Plan', 'Building Permit', 'Tax Receipt', 'EB Bill', 'Other'],
  constructionTypes: ['RCC Framed', 'Load Bearing', 'Steel Structure', 'Pre-engineered', 'Tiled Roof', 'Sheet Roof', 'Mixed', 'Not Applicable'],
  buildingConditions: ['Excellent', 'Good', 'Average', 'Poor', 'Dilapidated', 'Under Construction', 'Not Applicable'],
  roadAccessTypes: ['Main Road', 'Sub Road', 'Internal Road', 'Lane', 'No Direct Access'],
  amenities: ['Water Supply', 'Electricity', 'Drainage', 'Sewage', 'Street Lights', 'Public Transport', 'School', 'Hospital', 'Market', 'Parking', 'Lift', 'Security', 'Compound Wall'],
  floorUses: ['Residential', 'Commercial', 'Parking', 'Storage', 'Vacant', 'Other'],
  floorNames: ['Basement', 'Stilt', 'Ground', 'First', 'Second', 'Third', 'Fourth', 'Fifth', 'Terrace'],
  measurementCategories: ['PLOT', 'BUILDING', 'FLOOR', 'ROOM', 'OTHER'],
  lengthUnits: ['FT', 'M'],
  areaUnits: ['SQFT', 'SQM'],
  attachmentCategories: ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO', 'DOCUMENT_PHOTO', 'DOCUMENT', 'DRAWING_EXPORT', 'OTHER'],
} as const;
