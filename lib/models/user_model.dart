
class UserModel {
    UserModel copyWith({
      String? userId,
      String? email,
      String? name,
      String? role,
      String? linkedDeviceId,
      DateTime? createdAt,
      String? profileImageUrl,
      String? number,
      String? gender,
      int? age,
    }) {
      return UserModel(
        userId: userId ?? this.userId,
        email: email ?? this.email,
        name: name ?? this.name,
        role: role ?? this.role,
        linkedDeviceId: linkedDeviceId ?? this.linkedDeviceId,
        createdAt: createdAt ?? this.createdAt,
        profileImageUrl: profileImageUrl ?? this.profileImageUrl,
        number: number ?? this.number,
        gender: gender ?? this.gender,
        age: age ?? this.age,
      );
    }
  final String userId;
  final String email;
  final String name;
  final String role; // 'blind_user' or 'guardian'
  final String? linkedDeviceId;
  final DateTime? createdAt;
  final String? profileImageUrl;
  final String? number;
  final String? gender;
  final int? age;

  UserModel({
    required this.userId,
    required this.email,
    required this.name,
    required this.role,
    this.linkedDeviceId,
    this.createdAt,
    this.profileImageUrl,
    this.number,
    this.gender,
    this.age,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      userId: json['userId'],
      email: json['email'],
      name: json['name'],
      role: json['role'],
      linkedDeviceId: json['linkedDeviceId'],
      createdAt: json['createdAt'] != null 
          ? DateTime.parse(json['createdAt'].toDate().toString())
          : null,
      profileImageUrl: json['profileImageUrl'],
      number: json['number'],
      gender: json['gender'],
      age: json['age'] is int ? json['age'] : int.tryParse(json['age']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'email': email,
      'name': name,
      'role': role,
      'linkedDeviceId': linkedDeviceId,
      'createdAt': createdAt,
      'profileImageUrl': profileImageUrl,
      'number': number,
      'gender': gender,
      'age': age,
    };
  }
}