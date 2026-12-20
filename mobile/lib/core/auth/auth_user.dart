class AuthUser {
  AuthUser(this.json);
  final Map<String, dynamic> json;

  String get id => json['id'] as String;
  String get email => json['email'] as String;
  String get fullName => json['fullName'] as String? ?? '';
  String? get phone => json['phone'] as String?;
  String get role => json['role'] as String;
  String? get organizationName => (json['organization'] as Map?)?['name'] as String?;
  Map<String, dynamic>? get engineerProfile => (json['engineerProfile'] as Map?)?.cast<String, dynamic>();
  String get initials => fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();
}
