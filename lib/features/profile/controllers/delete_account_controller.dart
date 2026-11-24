import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:masti_adda_app/features/profile/models/delete_account_model.dart';
import 'package:masti_adda_app/features/profile/repositories/delete_account_datasource.dart';

class DeleteAccountController extends GetxController {
  final DeleteAccountDatasource _datasource = DeleteAccountDatasource();

  final RxBool isLoading = false.obs;
  final RxBool isSubmitting = false.obs;
  final Rxn<DeleteAccountData> deletionData = Rxn<DeleteAccountData>();
  final RxString selectedReason = 'Privacy Concerns'.obs;
  final TextEditingController commentsController = TextEditingController();

  final List<String> predefinedReasons = [
    'Privacy Concerns',
    'Security Concerns',
    'Too Many Ads',
    'Found an Alternative',
    'Not Using App',
    'Technical Issues',
    'Other',
  ];

  bool get hasPendingRequest =>
      deletionData.value?.status?.toLowerCase() == 'pending';

  @override
  void onInit() {
    super.onInit();
    fetchStatus();
  }

  @override
  void onClose() {
    commentsController.dispose();
    super.onClose();
  }

  /// Fetch existing deletion request status
  Future<void> fetchStatus() async {
    try {
      isLoading.value = true;
      final status = await _datasource.getDeletionStatus();
      deletionData.value = status;
    } finally {
      isLoading.value = false;
    }
  }

  /// Submit deletion request
  Future<DeleteAccountResponse> submitRequest() async {
    try {
      isSubmitting.value = true;
      final payload = DeleteAccountPayload(
        reason: selectedReason.value,
        comments: commentsController.text.trim(),
      );

      final response = await _datasource.submitDeleteRequest(payload);
      if (response.success && response.data != null) {
        deletionData.value = response.data;
      } else {
        // Re-check status in case user already had a pending request
        await fetchStatus();
      }
      return response;
    } finally {
      isSubmitting.value = false;
    }
  }
}
