import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../utils/image_helper.dart';
import '../../widgets/glass_container.dart';

class AdminPayoutDeskView extends StatefulWidget {
  final List<SaleOrderModel> orders;
  final VoidCallback onRefresh;
  final Future<void> Function(SaleOrderModel, String utr, {String? proofBase64}) onConfirmPayout;

  const AdminPayoutDeskView({
    super.key,
    required this.orders,
    required this.onRefresh,
    required this.onConfirmPayout,
  });

  @override
  State<AdminPayoutDeskView> createState() => _AdminPayoutDeskViewState();
}

class _AdminPayoutDeskViewState extends State<AdminPayoutDeskView> {
  List<SaleOrderModel> get _payoutOrders {
    return widget.orders.where((o) => ['OWNERSHIP_TRANSFERRED', 'CUSTOMER_ACCEPTED', 'READY_FOR_PAYOUT'].contains(o.status)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Sub-header indicator
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.currency_rupee_rounded, size: 16, color: AppTheme.primaryGreen),
                    const SizedBox(width: 4),
                    Text(
                      'Ready for Payout (${_payoutOrders.length})',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.primaryGreen),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                'Instant Disbursement Queue',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),

        // List
        Expanded(
          child: _payoutOrders.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.payments_outlined, size: 48, color: Colors.grey.shade300),
                      const SizedBox(height: 10),
                      Text(
                        'No orders awaiting payment!',
                        style: TextStyle(color: Colors.grey.shade600, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async => widget.onRefresh(),
                  color: AppTheme.primaryGreen,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                    itemCount: _payoutOrders.length,
                    itemBuilder: (ctx, idx) => _buildPayoutCard(_payoutOrders[idx]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPayoutCard(SaleOrderModel order) {
    final amount = order.finalPrice ?? order.estimatedPrice;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: GlassContainer(
        borderRadius: 20,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(order.saleCode.isNotEmpty ? order.saleCode : '#${order.id}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(
                  '₹${amount.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppTheme.darkGreen),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('${order.brandName} ${order.modelName} (${order.storage})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const Divider(height: 18),

            // Beneficiary details
            Row(
              children: [
                const Icon(Icons.account_balance_wallet_outlined, size: 16, color: AppTheme.primaryGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Beneficiary: ${order.beneficiaryName.isNotEmpty ? order.beneficiaryName : order.customerName} (${order.beneficiaryUpiId ?? order.customerPhone})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: Icon(order.beneficiaryType == 'CASH' ? Icons.payments_rounded : Icons.qr_code_rounded, size: 18),
                label: Text(
                  order.beneficiaryType == 'CASH' ? 'Confirm Cash Payout' : 'Authorize Payout & Enter UTR',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _showPayoutActionModal(order, amount),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPayoutActionModal(SaleOrderModel order, double amount) {
    final utrController = TextEditingController();
    final isCash = order.beneficiaryType == 'CASH';
    String? proofBase64;
    bool isPickingImage = false;
    bool isSubmitting = false;
    String? modalError;
    final photos = order.inspection?.photos ?? [];
    final mismatchCount = order.inspection?.mismatchCount ?? 0;
    Map<String, dynamic>? qrInfo;
    bool loadingQr = !isCash;
    bool qrRequested = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!isCash && !qrRequested) {
            qrRequested = true;
            ApiService().getPaymentQR(order.id).then((res) {
              if (ctx.mounted) {
                setModalState(() {
                  qrInfo = res;
                  loadingQr = false;
                });
              }
            }).catchError((_) {
              if (ctx.mounted) {
                setModalState(() => loadingQr = false);
              }
            });
          }

          final upiUri = qrInfo?['upi_uri']?.toString() ?? '';
          final upiId = (qrInfo?['beneficiary_upi_id']?.toString() ?? order.beneficiaryUpiId ?? '').trim();
          final bankAcc = (qrInfo?['beneficiary_account_no']?.toString() ?? '').trim();
          final bankIfsc = (qrInfo?['beneficiary_ifsc']?.toString() ?? '').trim();
          final payeeName = (qrInfo?['beneficiary_name']?.toString() ?? order.beneficiaryName).trim();

          return SafeArea(
            top: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
              child: Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10))),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Text('Payout Desk · ${order.saleCode.isNotEmpty ? order.saleCode : '#${order.id}'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                          ),
                          if (mismatchCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orange.shade300)),
                              child: Text(
                                '⚠ $mismatchCount Mismatch${mismatchCount > 1 ? 'es' : ''}',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.orange.shade900),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('Amount to ${isCash ? "Handover in Cash" : "Transfer"}: ₹${amount.toStringAsFixed(0)}', style: const TextStyle(color: AppTheme.darkGreen, fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 14),

                      if (!isCash) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Step 1: Pay Customer via UPI / Bank', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppTheme.textPrimary)),
                                  if (payeeName.isNotEmpty)
                                    Text(payeeName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (loadingQr)
                                const Center(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(vertical: 16),
                                    child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.2, color: AppTheme.primaryGreen)),
                                  ),
                                )
                              else if (upiUri.isNotEmpty) ...[
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.grey.shade200),
                                    ),
                                    child: Column(
                                      children: [
                                        QrImageView(
                                          data: upiUri,
                                          version: QrVersions.auto,
                                          size: 168,
                                          backgroundColor: Colors.white,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Scan with GPay / PhonePe · Pre-fills ₹${amount.toStringAsFixed(0)}',
                                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              if (upiId.isNotEmpty)
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text('UPI ID: $upiId', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.copy_rounded, size: 14),
                                      label: const Text('Copy UPI', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: upiId));
                                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('UPI ID copied'), duration: Duration(seconds: 1)));
                                      },
                                    ),
                                  ],
                                )
                              else if (bankAcc.isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(child: Text('A/C: $bankAcc', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                                        TextButton.icon(
                                          icon: const Icon(Icons.copy_rounded, size: 14),
                                          label: const Text('Copy A/C', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: bankAcc));
                                            ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Account number copied'), duration: Duration(seconds: 1)));
                                          },
                                        ),
                                      ],
                                    ),
                                    if (bankIfsc.isNotEmpty)
                                      Text('IFSC: $bankIfsc', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
                                  ],
                                )
                              else if (upiUri.isEmpty)
                                const Text(
                                  'No UPI ID on file — transfer using customer bank/phone details and enter UTR below.',
                                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                if (photos.isNotEmpty) ...[
                  Text(
                    'Inspection Proof (${photos.length} Photos · IMEI: ${order.inspection?.verifiedImei ?? order.imeiNumber ?? "Verified"})',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: photos.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final bytes = ImageHelper.decodeBase64(photos[idx].imageBase64);
                        if (bytes == null) return const SizedBox.shrink();
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(bytes, width: 68, height: 68, fit: BoxFit.cover, gaplessPlayback: true),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                if (isCash) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.green.shade200)),
                    child: const Row(
                      children: [
                        Icon(Icons.verified_user_outlined, color: Colors.green, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Cash on Pickup (COD): Delivery agent verifies the handover OTP with the customer. Tap Confirm below to mark this COD payout as completed.',
                            style: TextStyle(fontSize: 11, color: Colors.black87, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  const Text('Bank 12-Digit Reference (UTR Number) *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: utrController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      hintText: 'e.g. 432198765432',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Payment Screenshot Proof', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      if (proofBase64 != null)
                        TextButton(
                          onPressed: () => setModalState(() => proofBase64 = null),
                          child: const Text('Remove', style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    constraints: BoxConstraints(
                      minHeight: 82,
                      maxHeight: proofBase64 != null ? 170 : 110,
                    ),
                    clipBehavior: Clip.antiAlias,
                    padding: proofBase64 != null
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: proofBase64 != null ? AppTheme.primaryGreen : Colors.grey.shade300),
                    ),
                    child: isPickingImage
                        ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryGreen, strokeWidth: 2.5))
                        : proofBase64 != null && ImageHelper.decodeBase64(proofBase64) != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(13),
                                child: Image.memory(
                                  ImageHelper.decodeBase64(proofBase64)!,
                                  width: double.infinity,
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                ),
                              )
                            : const Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate_outlined, color: AppTheme.primaryGreen, size: 26),
                                  SizedBox(height: 4),
                                  Text(
                                    'Upload Payment Screenshot via Gallery or Camera (Optional)',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.photo_library_outlined, size: 16),
                          label: const Text('Gallery', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          onPressed: (isPickingImage || isSubmitting)
                              ? null
                              : () async {
                                  setModalState(() {
                                    isPickingImage = true;
                                    modalError = null;
                                  });
                                  final b64 = await ImageHelper.pickImageAsBase64(
                                    source: ImageSource.gallery,
                                    maxWidth: 720,
                                    maxHeight: 720,
                                    imageQuality: 65,
                                  );
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isPickingImage = false;
                                      if (b64 != null) {
                                        proofBase64 = b64;
                                      } else {
                                        modalError = 'No image selected from gallery.';
                                      }
                                    });
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.camera_alt_outlined, size: 16),
                          label: const Text('Camera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          onPressed: (isPickingImage || isSubmitting)
                              ? null
                              : () async {
                                  setModalState(() {
                                    isPickingImage = true;
                                    modalError = null;
                                  });
                                  final b64 = await ImageHelper.pickImageAsBase64(
                                    source: ImageSource.camera,
                                    maxWidth: 720,
                                    maxHeight: 720,
                                    imageQuality: 65,
                                  );
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isPickingImage = false;
                                      if (b64 != null) {
                                        proofBase64 = b64;
                                      } else {
                                        modalError = 'Camera capture cancelled or permission denied.';
                                      }
                                    });
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                ],
                if (modalError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Text(
                      modalError!,
                      style: TextStyle(color: Colors.red.shade800, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            final code = isCash ? '' : utrController.text.trim();
                            if (!isCash && code.isEmpty) {
                              setModalState(() {
                                modalError = 'Please enter the 12-digit UTR / Reference number.';
                              });
                              return;
                            }
                            setModalState(() {
                              isSubmitting = true;
                              modalError = null;
                            });
                            try {
                              await widget.onConfirmPayout(order, code, proofBase64: proofBase64);
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (e) {
                              if (ctx.mounted) {
                                setModalState(() {
                                  isSubmitting = false;
                                  modalError = e.toString().replaceFirst('Exception: ', '');
                                });
                              }
                            }
                          },
                    child: isSubmitting
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                        : Text(isCash ? 'Confirm Cash Payout' : 'Confirm Payment & Mark Paid', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
        },
      ),
    );
  }
}
