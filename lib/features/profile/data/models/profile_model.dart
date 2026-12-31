import '../../../../core/codes/user_code.dart';

class ProfileModel {
  final String id;
  final String fullName;
  final String? phone;
  final String? avatarPath;
  final String role;
  final String verificationStatus;
  final String accountStatus;
  final String? userCode;
  final DateTime createdAt;
  final DateTime updatedAt;
  const ProfileModel(
      {required this.id,
      required this.fullName,
      this.phone,
      this.avatarPath,
      required this.role,
      required this.verificationStatus,
      required this.accountStatus,
      this.userCode,
      required this.createdAt,
      required this.updatedAt});
  factory ProfileModel.fromJson(Map<String, dynamic> j) => ProfileModel(
        id: j['id'] as String,
        fullName: j['full_name'] as String,
        phone: j['phone'] as String?,
        avatarPath: j['avatar_path'] as String?,
        role: j['role'] as String,
        verificationStatus: j['verification_status'] as String,
        accountStatus: j['account_status'] as String,
        userCode: j['user_code'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String),
        updatedAt: DateTime.parse(j['updated_at'] as String),
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'phone': phone,
        'avatar_path': avatarPath,
        'role': role,
        'verification_status': verificationStatus,
        'account_status': accountStatus,
        'user_code': userCode,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String()
      };
}

/// Display code (stored value, or stable derived code pre-migration).
extension ProfileCode on ProfileModel {
  String get displayCode => UserCode.forUser(id, role: role, stored: userCode);
}
