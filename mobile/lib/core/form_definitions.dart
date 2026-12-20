/// Option lists for inspection forms, fetched from GET /config/form-definitions
/// and cached offline. [FormDefs.fallback] mirrors the server defaults.
class FormDefs {
  FormDefs(Map<String, dynamic> j)
      : propertyTypes = _l(j, 'propertyTypes'),
        ownershipTypes = _l(j, 'ownershipTypes'),
        documentTypes = _l(j, 'documentTypes'),
        constructionTypes = _l(j, 'constructionTypes'),
        buildingConditions = _l(j, 'buildingConditions'),
        roadAccessTypes = _l(j, 'roadAccessTypes'),
        amenities = _l(j, 'amenities'),
        floorUses = _l(j, 'floorUses'),
        floorNames = _l(j, 'floorNames'),
        maxUploadBytes = ((j['upload'] as Map?)?['maxBytes'] as int?) ?? 15 * 1024 * 1024,
        maps = j['maps'] is Map ? Map<String, dynamic>.from(j['maps']) : null,
        location = j['location'] is Map ? Map<String, dynamic>.from(j['location']) : null;

  static List<String> _l(Map<String, dynamic> j, String k) => List<String>.from(j[k] as List? ?? _defaults[k] as List);

  final List<String> propertyTypes, ownershipTypes, documentTypes, constructionTypes, buildingConditions, roadAccessTypes, amenities, floorUses, floorNames;
  final int maxUploadBytes;
  /// Map tile / geocoder configuration and GPS rules from the server.
  final Map<String, dynamic>? maps, location;

  static final fallback = FormDefs(const {});

  static const _defaults = <String, Object>{
    'propertyTypes': ['Independent House', 'Apartment', 'Villa', 'Vacant Plot', 'Commercial', 'Industrial', 'Agricultural Land', 'Mixed Use', 'Other'],
    'ownershipTypes': ['Freehold', 'Leasehold', 'Joint', 'Company', 'Trust', 'Other'],
    'documentTypes': ['Sale Deed', 'Patta', 'Chitta', 'Encumbrance Certificate', 'Approved Plan', 'Building Permit', 'Tax Receipt', 'EB Bill', 'Other'],
    'constructionTypes': ['RCC Framed', 'Load Bearing', 'Steel Structure', 'Pre-engineered', 'Tiled Roof', 'Sheet Roof', 'Mixed', 'Not Applicable'],
    'buildingConditions': ['Excellent', 'Good', 'Average', 'Poor', 'Dilapidated', 'Under Construction', 'Not Applicable'],
    'roadAccessTypes': ['Main Road', 'Sub Road', 'Internal Road', 'Lane', 'No Direct Access'],
    'amenities': ['Water Supply', 'Electricity', 'Drainage', 'Sewage', 'Street Lights', 'Public Transport', 'School', 'Hospital', 'Market', 'Parking', 'Lift', 'Security', 'Compound Wall'],
    'floorUses': ['Residential', 'Commercial', 'Parking', 'Storage', 'Vacant', 'Other'],
    'floorNames': ['Basement', 'Stilt', 'Ground', 'First', 'Second', 'Third', 'Fourth', 'Fifth', 'Terrace'],
  };
}
