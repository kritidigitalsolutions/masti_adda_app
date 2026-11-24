class DeleteAccountPayload {
  final String reason;
  final String comments;

  DeleteAccountPayload({
    required this.reason,
    this.comments = '',
  });

  Map<String, dynamic> toJson() {
    return {
      'reason': reason,
      'comments': comments,
    };
  }
}

class DeleteAccountData {
  final String? id;
  final String? user;
  final String? userName;
  final String? userEmail;
  final String? userPhone;
  final String? reason;
  final String? comments;
  final String? status;
  final String? adminRemark;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  DeleteAccountData({
    this.id,
    this.user,
    this.userName,
    this.userEmail,
    this.userPhone,
    this.reason,
    this.comments,
    this.status,
    this.adminRemark,
    this.createdAt,
    this.updatedAt,
  });

  factory DeleteAccountData.fromJson(Map<String, dynamic> json) {
    return DeleteAccountData(
      id: json['_id']?.toString(),
      user: json['user']?.toString(),
      userName: json['userName']?.toString(),
      userEmail: json['userEmail']?.toString(),
      userPhone: json['userPhone']?.toString(),
      reason: json['reason']?.toString(),
      comments: json['comments']?.toString(),
      status: json['status']?.toString(),
      adminRemark: json['adminRemark']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) '_id': id,
      if (user != null) 'user': user,
      if (userName != null) 'userName': userName,
      if (userEmail != null) 'userEmail': userEmail,
      if (userPhone != null) 'userPhone': userPhone,
      if (reason != null) 'reason': reason,
      if (comments != null) 'comments': comments,
      if (status != null) 'status': status,
      if (adminRemark != null) 'adminRemark': adminRemark,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    };
  }
}

class DeleteAccountResponse {
  final bool success;
  final String message;
  final DeleteAccountData? data;

  DeleteAccountResponse({
    required this.success,
    required this.message,
    this.data,
  });

  factory DeleteAccountResponse.fromJson(Map<String, dynamic> json) {
    return DeleteAccountResponse(
      success: json['success'] == true,
      message: json['message']?.toString() ?? '',
      data: json['data'] != null && json['data'] is Map<String, dynamic>
          ? DeleteAccountData.fromJson(json['data'])
          : null,
    );
  }
}
