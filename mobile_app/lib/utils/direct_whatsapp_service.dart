import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';

class DirectWhatsAppService {
  static const MethodChannel _channel = MethodChannel('in.recell1103.recell_1103/whatsapp');

  /// Directly opens WhatsApp to the customer's chat with the PDF bill attached (Option A)
  static Future<bool> sendBillToCustomerWhatsApp({
    required String saleCode,
    String? phone,
    String? customerName,
  }) async {
    try {
      // 1. Fetch official receipt message and phone from backend
      final receiptData = await ApiService().getWhatsAppReceipt(saleCode);
      final customerPhone = (phone != null && phone.isNotEmpty)
          ? phone
          : (receiptData['phone']?.toString() ?? '');
      final message = receiptData['message_text']?.toString() ??
          'Please find attached your official Bill from ZUNO BuyBack.';

      // 2. Fetch PDF bytes in memory
      final pdfBytes = await ApiService().getInvoicePdfBytes(saleCode);
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/ZUNO_Bill_$saleCode.pdf');
      await file.writeAsBytes(pdfBytes, flush: true);

      // 3. On Android: trigger direct package intent (Option A)
      if (!kIsWeb && Platform.isAndroid) {
        try {
          final res = await _channel.invokeMethod<bool>('shareDirectWhatsAppPdf', {
            'filePath': file.path,
            'phone': customerPhone,
            'text': message,
          });
          if (res == true) return true;
        } on PlatformException catch (pe) {
          debugPrint('Direct WhatsApp MethodChannel warning: ${pe.message}');
        }
      }

      // 4. Fallback if MethodChannel fails or on iOS
      if (customerPhone.isNotEmpty) {
        final cleanPhone = customerPhone.replaceAll(RegExp(r'\D'), '');
        final target = cleanPhone.length == 10 ? '91$cleanPhone' : cleanPhone;
        final waUrl = Uri.parse('whatsapp://send?phone=$target&text=${Uri.encodeComponent(message)}');
        if (await canLaunchUrl(waUrl)) {
          await launchUrl(waUrl, mode: LaunchMode.externalApplication);
          return true;
        }
      }

      // 5. Final fallback: standard share
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: 'ZUNO_Bill_$saleCode.pdf')],
        text: message,
      );
      return true;
    } catch (e) {
      debugPrint('Error in DirectWhatsAppService: $e');
      return false;
    }
  }
}
