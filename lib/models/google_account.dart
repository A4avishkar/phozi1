class GoogleAccount {
  final String email;
  final String displayName;
  final String photoUrl;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  GoogleAccount({
    required this.email,
    required this.displayName,
    required this.photoUrl,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  Map<String, dynamic> toJson() => {
    'email': email,
    'displayName': displayName,
    'photoUrl': photoUrl,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
  };

  factory GoogleAccount.fromJson(Map<String, dynamic> json) => GoogleAccount(
    email: json['email'],
    displayName: json['displayName'],
    photoUrl: json['photoUrl'],
    accessToken: json['accessToken'],
    refreshToken: json['refreshToken'],
    expiresAt: DateTime.parse(json['expiresAt']),
  );
} 