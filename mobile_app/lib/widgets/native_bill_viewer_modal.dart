import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../config/theme.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../utils/app_toast.dart';

class NativeBillViewerModal {
  static void show(BuildContext context, SaleOrderModel order) {
    if (!ApiService.billingEnabledNotifier.value) {
      AppToast.error(context, 'Billing feature is currently disabled by administrator.');
      return;
    }
    final price = order.finalPrice ?? order.estimatedPrice;
    final rawUtr = order.payment?.utrNumber ?? '';
    final isCash = order.beneficiaryType == 'CASH' ||
        (order.payment?.paymentMethod.toUpperCase().contains('CASH') == true) ||
        rawUtr.toUpperCase().startsWith('CASH');
    final utr = isCash ? '' : rawUtr;
    final payMethod = order.payment?.paymentMethod ??
        (isCash ? 'CASH' : (order.beneficiaryUpiId != null ? 'UPI' : 'Bank IMPS'));
    final invSuffix = order.payment?.id != null
        ? order.payment!.id.toString().padLeft(4, '0')
        : order.saleCode.replaceAll('PHN-', '');
    final now = DateTime.now();
    final invNo = 'INV-${now.year}-${now.month.toString().padLeft(2, '0')}-$invSuffix';
    final dateStr = '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        contentPadding: EdgeInsets.zero,
        content: Container(
          width: MediaQuery.of(context).size.width * 0.92,
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.black, width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Navy Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF0E3255),
                  borderRadius: BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('BILL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 0.5)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('BILL NO: $invNo', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 8.5)),
                        Text('DATE: $dateStr', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 8.5)),
                      ],
                    ),
                  ],
                ),
              ),

              // Scrollable Body
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand Header (Logo)
                      Center(
                        child: Column(
                          children: [
                            Image.asset('assets/icon/zuno_logo.png', height: 44, width: 44, errorBuilder: (_, __, ___) => const Icon(Icons.shield_rounded, color: Color(0xFF65A30D), size: 36)),
                            const SizedBox(height: 3),
                            const Text('ZUNO BuyBack', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFF111315))),
                            const Text('HELPLINE: +91 63834 45017', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Colors.black87)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Customer & Payment Info Box
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F7FF),
                          border: Border.all(color: Colors.black, width: 1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('BILL TO: ${order.customerName}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10)),
                            Text('PHONE: ${order.customerPhone}', style: const TextStyle(fontSize: 9.5, color: Color(0xFF334155))),
                            const Divider(height: 8, thickness: 0.5, color: Colors.black26),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('PAYMENT: $payMethod', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                                const Text('STATUS: PAID', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Color(0xFF059669))),
                              ],
                            ),
                            if (utr.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text('UTR: $utr', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF059669))),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Itemized Table
                      Container(
                        decoration: BoxDecoration(border: Border.all(color: Colors.black, width: 1)),
                        child: Column(
                          children: [
                            Container(
                              color: const Color(0xFFF1F5F9),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              child: const Row(
                                children: [
                                  Expanded(flex: 3, child: Text('DESCRIPTION', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900))),
                                  Expanded(flex: 1, child: Text('QTY', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900))),
                                  Expanded(flex: 2, child: Text('AMOUNT', textAlign: TextAlign.right, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900))),
                                ],
                              ),
                            ),
                            const Divider(height: 1, thickness: 1, color: Colors.black),
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          order.isCustomDevice
                                              ? (order.customDeviceName ?? "Custom Device")
                                              : '${order.brandName} ${order.modelName} (${order.storage})',
                                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                                        ),
                                        Text('IMEI: ${order.imeiNumber ?? "Verified"}', style: const TextStyle(fontSize: 8.5, color: Color(0xFF475569))),
                                        Text('Order: #${order.saleCode}', style: const TextStyle(fontSize: 8, color: Color(0xFF64748B))),
                                      ],
                                    ),
                                  ),
                                  const Expanded(flex: 1, child: Text('1', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
                                  Expanded(
                                    flex: 2,
                                    child: Text('₹${price.toStringAsFixed(2)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              color: const Color(0xFF0E3255),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('GRAND TOTAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 10)),
                                  Text('₹${price.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Terms & Conditions (Option 2: Maximum Protection)
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(border: Border.all(color: Colors.black38)),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('TERMS & CONDITIONS', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900)),
                            SizedBox(height: 3),
                            Text('1. CUSTOMER CONFIRMS SOLE LAWFUL OWNERSHIP OF DEVICE & IMEI.', style: TextStyle(fontSize: 7.2, color: Color(0xFF334155))),
                            Text('2. ALL OWNERSHIP & TITLE IRREVOCABLY TRANSFERRED UPON PAYMENT.', style: TextStyle(fontSize: 7.2, color: Color(0xFF334155))),
                            Text('3. CERTIFIED 100% PERMANENT DATA SANITIZATION (ISO/IEC 27001).', style: TextStyle(fontSize: 7.2, color: Color(0xFF334155))),
                            Text('4. SALE IS FINAL; CANNOT BE CANCELLED OR RECLAIMED BY CUSTOMER.', style: TextStyle(fontSize: 7.2, color: Color(0xFF334155))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Auto E-Sign Badge
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF2FCE2),
                          border: Border.all(color: const Color(0xFF65A30D), width: 1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Column(
                          children: [
                            Text('🟩 ZUNO BUYBACK 🟩', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Color(0xFF111315))),
                            Text('DIGITALLY VERIFIED & E-SIGNED', style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: Color(0xFF65A30D))),
                            Text('AUTHORISED AUTO E-SIGNATURE', style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.bold, color: Colors.black)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Center(
                        child: Text(
                          'Computer-generated bill. No physical signature required.',
                          style: TextStyle(fontSize: 7.5, color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom Actions
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Colors.black12)),
                  borderRadius: BorderRadius.only(bottomLeft: Radius.circular(16), bottomRight: Radius.circular(16)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          backgroundColor: AppTheme.primaryGreen,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.download_rounded, size: 14, color: Colors.white),
                        label: const Text('Download Bill', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await downloadBillPdf(context, order.saleCode);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const MethodChannel _fileChannel = MethodChannel('com.zuno.buyback/whatsapp');

  static Future<void> openPdfFile(BuildContext context, String filePath) async {
    try {
      await _fileChannel.invokeMethod('openPdfFile', {'filePath': filePath});
    } catch (e) {
      if (context.mounted) {
        AppToast.error(context, 'No PDF viewer available: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    }
  }

  /// Securely downloads the authenticated customer/admin PDF bill directly to device storage.
  /// Shows progress with Cancel, saved location with Open button, or "Download cancelled".
  static Future<void> downloadBillPdf(BuildContext context, String saleCode) async {
    if (!ApiService.billingEnabledNotifier.value) {
      if (context.mounted) {
        AppToast.error(context, 'Billing feature is currently disabled by administrator.');
      }
      return;
    }
    final client = http.Client();
    bool cancelled = false;
    final fileName = 'ZUNO_Bill_$saleCode.pdf';

    if (context.mounted) {
      AppToast.show(
        context,
        'Downloading $fileName...',
        actionLabel: 'Cancel',
        onAction: () {
          cancelled = true;
          client.close();
        },
        duration: const Duration(seconds: 25),
      );
    }

    try {
      final pdfBytes = await ApiService().getInvoicePdfBytes(saleCode, client: client);
      if (cancelled) {
        if (context.mounted) {
          AppToast.show(context, 'Download cancelled');
        }
        return;
      }

      File? savedFile;
      String locationLabel = fileName;

      if (Platform.isAndroid) {
        final downloadsDir = Directory('/storage/emulated/0/Download');
        if (await downloadsDir.exists()) {
          try {
            final f = File('${downloadsDir.path}/$fileName');
            await f.writeAsBytes(pdfBytes, flush: true);
            savedFile = f;
            locationLabel = 'Downloads/$fileName';
          } catch (_) {
            // Fallback if Android Scoped Storage restricts direct /Download write
          }
        }
        if (savedFile == null) {
          final extDir = await getExternalStorageDirectory();
          if (extDir != null) {
            final f = File('${extDir.path}/$fileName');
            await f.writeAsBytes(pdfBytes, flush: true);
            savedFile = f;
            locationLabel = 'Android/data/.../files/$fileName';
          }
        }
      }

      if (savedFile == null) {
        final docsDir = await getApplicationDocumentsDirectory();
        final f = File('${docsDir.path}/$fileName');
        await f.writeAsBytes(pdfBytes, flush: true);
        savedFile = f;
        locationLabel = 'Documents/$fileName';
      }

      if (cancelled) {
        if (context.mounted) {
          AppToast.show(context, 'Download cancelled');
        }
        return;
      }

      if (context.mounted) {
        final targetPath = savedFile.path;
        AppToast.show(
          context,
          'Bill saved: $locationLabel',
          backgroundColor: AppTheme.darkGreen,
          actionLabel: 'Open',
          onAction: () => openPdfFile(context, targetPath),
        );
      }
    } catch (e) {
      if (context.mounted) {
        if (cancelled) {
          AppToast.show(context, 'Download cancelled');
        } else {
          AppToast.show(
            context,
            'Could not download bill: ${e.toString().replaceFirst('Exception: ', '')}',
            backgroundColor: Colors.red,
          );
        }
      }
    } finally {
      client.close();
    }
  }
}
