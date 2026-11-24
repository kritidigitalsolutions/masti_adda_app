import 'package:flutter/foundation.dart';
import 'package:masti_adda_app/constants/app_url.dart';
import 'package:masti_adda_app/core/data/exception/app_exception.dart';
import 'package:masti_adda_app/core/data/network/network_api_service.dart';
import 'package:masti_adda_app/features/profile/models/delete_account_model.dart';

class DeleteAccountDatasource {
  final NetworkApiService _apiService = NetworkApiService();

  /// Submit Account Deletion Request
  Future<DeleteAccountResponse> submitDeleteRequest(
      DeleteAccountPayload payload) async {
    try {
      final response = await _apiService.postApi(
        AppUrl.deleteAccountRequest,
        payload.toJson(),
      );

      debugPrint('📦 [DELETE ACCOUNT SUBMIT RESPONSE]: $response');
      if (response != null && response is Map<String, dynamic>) {
        return DeleteAccountResponse.fromJson(response);
      }
      return DeleteAccountResponse(
        success: true,
        message: 'Your account deletion request has been submitted successfully.',
      );
    } on AppException catch (e) {
      debugPrint('❌ [DELETE ACCOUNT SUBMIT APP EXCEPTION]: ${e.message}');
      return DeleteAccountResponse(
        success: false,
        message: e.message ?? 'Failed to submit request',
      );
    } catch (e) {
      debugPrint('❌ [DELETE ACCOUNT SUBMIT ERROR]: $e');
      return DeleteAccountResponse(
        success: false,
        message: e.toString(),
      );
    }
  }

  /// Check Status of Previous Request
  Future<DeleteAccountData?> getDeletionStatus() async {
    try {
      final response = await _apiService.getApi(AppUrl.deleteAccountStatus);
      debugPrint('📦 [DELETE ACCOUNT STATUS RESPONSE]: $response');
      if (response != null &&
          response is Map<String, dynamic> &&
          response['data'] != null &&
          response['data'] is Map<String, dynamic>) {
        return DeleteAccountData.fromJson(response['data']);
      }
      return null;
    } catch (e) {
      debugPrint('❌ [DELETE ACCOUNT STATUS ERROR]: $e');
      return null;
    }
  }
}
