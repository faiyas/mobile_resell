import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/theme.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/draft_sell_service.dart';
import '../services/customer_cache_service.dart';
import '../widgets/glass_container.dart';
import 'sell_wizard/category_selection_screen.dart';
import 'sell_wizard/device_health_check_screen.dart';
import 'sell_wizard/questionnaire_screen.dart';
import 'sell_wizard/quote_and_booking_screen.dart';
import 'orders/track_order_screen.dart';
import 'agent/agent_dashboard_screen.dart';
import 'agent/agent_inspection_screen.dart';
import 'admin/admin_portal_screen.dart';
import 'auth/profile_onboarding_screen.dart';
import 'auth/auth_modal_sheet.dart';
import '../widgets/privacy_policy_modal.dart';
import '../services/app_update_service.dart';
import '../services/app_notification_service.dart';
import '../services/live_sync_service.dart';
import '../widgets/notification_center_sheet.dart';
import '../utils/contact_launcher.dart';
import '../widgets/brand_logo.dart';
import '../utils/image_helper.dart';
import 'splash_screen.dart';
import '../utils/app_toast.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _api = ApiService();
  int _currentIndex = 0;
  bool _isLoading = false;
  String _adminViewMode = 'ADMIN'; // 'ADMIN' | 'AGENT' | 'CUSTOMER' (strictly for Admin role testing)

  List<CMSSectionModel> _cmsSections = [];
  List<DeviceCategoryModel> _categories = [];
  List<BrandModel> _brands = [];
  SellDraftData? _savedDraft;
  SaleOrderModel? _agentActiveSale;
  final ScrollController _brandsScrollController = ScrollController();
  Timer? _brandsAutoScrollTimer;

  // Hero Carousel Controllers
  final PageController _heroPageController = PageController();
  int _currentHeroSlide = 0;
  Timer? _heroAutoScrollTimer;
  bool _onboardingGateOpen = false;
  StreamSubscription<Set<String>>? _syncSub;

  @override
  void initState() {
    super.initState();
    _loadInitialData().whenComplete(_enforceOnboardingIfIncomplete);
    WidgetsBinding.instance.addPostFrameCallback((_) => _enforceOnboardingIfIncomplete());
    ContactLauncher.refreshFromServer().then((_) {
      if (mounted) setState(() {});
    });
    AppNotificationService().syncRemoteNotifications();
    LiveSyncService().start();
    _syncSub = LiveSyncService().stream.listen((changed) async {
      if (!mounted) return;
      if (changed.contains('profile')) {
        try {
          await _api.getProfile();
          if (mounted) {
            setState(() {});
            _enforceOnboardingIfIncomplete();
          }
        } catch (_) {}
      }
      if (changed.contains('catalog')) {
        _loadInitialData();
      }
    });
  }

  Future<void> _enforceOnboardingIfIncomplete() async {
    if (!mounted || _onboardingGateOpen) return;
    final user = _api.currentUser;
    if (user == null) return;
    if (!ProfileOnboardingScreen.isProfileIncomplete(user)) return;

    _onboardingGateOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileOnboardingScreen(
          onCompleted: () {
            if (mounted) setState(() {});
          },
        ),
      ),
    );
    _onboardingGateOpen = false;
    if (mounted) setState(() {});
  }

  Future<void> _checkAppUpdates() async {}

  @override
  void dispose() {
    _syncSub?.cancel();
    _heroAutoScrollTimer?.cancel();
    _heroPageController.dispose();
    _brandsAutoScrollTimer?.cancel();
    _brandsScrollController.dispose();
    super.dispose();
  }

  void _startHeroAutoScroll() {
    _heroAutoScrollTimer?.cancel();
    _heroAutoScrollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_heroPageController.hasClients) return;
      final hero = _cmsSections.isNotEmpty
          ? _cmsSections.firstWhere(
              (s) => s.sectionType.toUpperCase() == 'HERO_CAROUSEL',
              orElse: () => _cmsSections.firstWhere(
                (s) => s.dataJson.containsKey('slides'),
                orElse: () => _cmsSections.first,
              ),
            )
          : null;
      int count = 1;
      if (hero != null && hero.dataJson['slides'] is List) {
        final list = hero.dataJson['slides'] as List;
        final validSlides = list
            .where((e) => e != null && e is Map)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((s) => s['is_active'] != false)
            .toList();
        if (validSlides.isNotEmpty) count = validSlides.length;
      }
      if (count <= 1) return;
      final next = (_currentHeroSlide + 1) % count;
      _heroPageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeInOut,
      );
    });
  }

  void _startBrandsAutoScroll() {
    _brandsAutoScrollTimer?.cancel();
    _brandsAutoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!_brandsScrollController.hasClients) return;
      final maxExtent = _brandsScrollController.position.maxScrollExtent;
      final currentOffset = _brandsScrollController.offset;
      if (currentOffset >= maxExtent) {
        _brandsScrollController.jumpTo(0);
      } else {
        _brandsScrollController.jumpTo(currentOffset + 1.2);
      }
    });
  }

  Future<void> _loadInitialData() async {
    // 1. Instant Load from Local Device Storage (or ApiService memory preloaded during splash)
    await CustomerCacheService.hydrateApiFromLocalCache(_api);
    var cachedCms = await CustomerCacheService.getCachedCMSSections();
    var cachedCats = await CustomerCacheService.getCachedCategories();
    var cachedBrands = await CustomerCacheService.getCachedBrands();
    final draft = await DraftSellService.getDraft();

    // If local storage is empty, fetch real live data directly from ApiService
    if (cachedCats.isEmpty || cachedBrands.isEmpty) {
      try {
        final results = await Future.wait<dynamic>([
          _api.getCMSSections(),
          _api.getDeviceCategories(),
          _api.getBrands(),
        ]);
        if (results[0] is List<CMSSectionModel> && (results[0] as List).isNotEmpty) {
          cachedCms = results[0] as List<CMSSectionModel>;
        }
        if (results[1] is List<DeviceCategoryModel> && (results[1] as List).isNotEmpty) {
          cachedCats = results[1] as List<DeviceCategoryModel>;
        }
        if (results[2] is List<BrandModel> && (results[2] as List).isNotEmpty) {
          cachedBrands = results[2] as List<BrandModel>;
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _cmsSections = cachedCms;
        _categories = cachedCats;
        _brands = cachedBrands;
        _isLoading = false;
        _savedDraft = draft;
      });

      if (_brands.isNotEmpty) _startBrandsAutoScroll();
      _startHeroAutoScroll();
    }

    // 2. Silent Background Delta Sync (Runs in background without blocking UI or showing spinner)
    CustomerCacheService.syncCustomerDataSilently(_api).then((hasChanges) async {
      if (hasChanges && mounted) {
        final freshCms = await CustomerCacheService.getCachedCMSSections();
        final freshCats = await CustomerCacheService.getCachedCategories();
        final freshBrands = await CustomerCacheService.getCachedBrands();

        setState(() {
          _cmsSections = freshCms;
          _categories = freshCats;
          _brands = freshBrands;
        });

        if (freshBrands.isNotEmpty) _startBrandsAutoScroll();
        _startHeroAutoScroll();
      }
    }).catchError((_) {});
  }

  void _resumeDraft(SellDraftData draft) {
    if (draft.brand == null || draft.model == null || draft.variant == null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const CategorySelectionScreen()));
      return;
    }

    if (draft.isQuestionnaireCompleted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => QuoteAndBookingScreen(
            brand: draft.brand!,
            model: draft.model!,
            variant: draft.variant!,
            selectedOptionCodes: draft.selectedOptionCodes,
            isCustomDevice: draft.isCustomDevice,
            customDeviceName: draft.customDeviceName,
            customDeviceCategory: draft.customDeviceCategory,
            customDeviceSpecs: draft.customDeviceSpecs,
            customExpectedPrice: draft.customExpectedPrice,
            otherDefectsNotes: draft.otherDefectsNotes,
            customStepNotes: draft.customStepNotes,
          ),
        ),
      ).then((_) => _loadInitialData());
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => QuestionnaireScreen(
            brand: draft.brand!,
            model: draft.model!,
            variant: draft.variant!,
            isCustomDevice: draft.isCustomDevice,
            customDeviceName: draft.customDeviceName,
            customDeviceCategory: draft.customDeviceCategory,
            customDeviceSpecs: draft.customDeviceSpecs,
            customExpectedPrice: draft.customExpectedPrice,
            initialStepIndex: draft.currentStepIndex,
            initialSelectedOptionCodes: draft.selectedOptionCodes,
            initialCustomStepNotes: draft.customStepNotes,
          ),
        ),
      ).then((_) => _loadInitialData());
    }
  }

  Widget _buildBrandLogo(BrandModel brand) {
    if (brand.logoBase64 != null && brand.logoBase64!.trim().isNotEmpty) {
      try {
        final clean = brand.logoBase64!.contains(',') ? brand.logoBase64!.split(',').last : brand.logoBase64!;
        final bytes = base64Decode(clean);
        return Image.memory(
          bytes,
          width: 26,
          height: 26,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _getBrandEmblem(brand.name),
        );
      } catch (_) {
        return _getBrandEmblem(brand.name);
      }
    }
    return _getBrandEmblem(brand.name);
  }

  Widget _getBrandEmblem(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('apple')) {
      return const Icon(Icons.apple, size: 24, color: Colors.black87);
    } else if (lower.contains('samsung')) {
      return const Text('S', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF1428A0)));
    } else if (lower.contains('oneplus')) {
      return const Text('1+', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Colors.red));
    } else if (lower.contains('google')) {
      return const Text('G', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF4285F4)));
    } else if (lower.contains('xiaomi') || lower.contains('mi')) {
      return const Text('mi', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFFFF6900)));
    } else if (lower.contains('nothing')) {
      return const Text('//', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Colors.black87));
    }
    return const Icon(Icons.phone_android, color: AppTheme.primaryGreen, size: 20);
  }

  Widget _buildResumeDraftCard(SellDraftData draft) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: AppTheme.heroGlassGradient,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.electricLime.withValues(alpha: 0.45), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: AppTheme.electricLime.withValues(alpha: 0.16),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.electricLime,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 14, color: AppTheme.carbonDark),
                      SizedBox(width: 4),
                      Text(
                        'RESUME SELLING',
                        style: TextStyle(color: AppTheme.carbonDark, fontSize: 10, fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () async {
                    await DraftSellService.clearDraft();
                    setState(() => _savedDraft = null);
                  },
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 18, color: Colors.white70),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: draft.brand != null
                        ? _buildBrandLogo(draft.brand!)
                        : const Icon(Icons.devices_other_rounded, color: AppTheme.carbonDark, size: 24),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        draft.deviceDisplayName,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${draft.specSubtitle} · Est. ₹${draft.estimatedPrice.toStringAsFixed(0)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppTheme.electricLime),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _resumeDraft(draft),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.electricLime,
                    foregroundColor: AppTheme.carbonDark,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Resume', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAuth() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AuthModalSheet(onSuccess: () => setState(() {})),
    );
  }

  void _showOtherCategoryGadgetModal(BuildContext context) {
    final nameCtrl = TextEditingController();
    final specsCtrl = TextEditingController(text: '128GB');
    final priceCtrl = TextEditingController(text: '10000');
    String selectedCat = 'Laptop';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.95),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                border: Border.all(color: AppTheme.glassBorder, width: 1.5),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 5,
                        decoration: BoxDecoration(color: AppTheme.border, borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Row(
                      children: [
                        Icon(Icons.devices_other_rounded, color: AppTheme.primaryGreen),
                        SizedBox(width: 10),
                        Text('Sell Other Gadget Category', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text('Select category and describe your device for an instant offer.', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                    const SizedBox(height: 16),

                    const Text('Which device are you selling?', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        {'label': 'Laptop / Mac', 'icon': Icons.laptop_mac, 'val': 'Laptop'},
                        {'label': 'Smartwatch', 'icon': Icons.watch, 'val': 'Smartwatch'},
                        {'label': 'Earbuds / Audio', 'icon': Icons.headphones, 'val': 'Audio'},
                        {'label': 'Gaming Console', 'icon': Icons.sports_esports, 'val': 'Console'},
                        {'label': 'Custom Gadget', 'icon': Icons.devices_other, 'val': 'Others'},
                      ].map((item) {
                        final val = item['val'] as String;
                        final isSel = selectedCat == val;
                        return ChoiceChip(
                          avatar: Icon(item['icon'] as IconData, size: 16, color: isSel ? Colors.white : AppTheme.primaryGreen),
                          label: Text(item['label'] as String, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isSel ? Colors.white : AppTheme.textPrimary)),
                          selected: isSel,
                          selectedColor: AppTheme.primaryGreen,
                          backgroundColor: Colors.white,
                          side: BorderSide(color: isSel ? AppTheme.primaryGreen : AppTheme.border),
                          onSelected: (selected) {
                            if (selected) setModalState(() => selectedCat = val);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),

                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Brand & Device Model *',
                        hintText: 'e.g. Apple MacBook Air M1, Galaxy Watch 4, PS5...',
                        prefixIcon: Icon(Icons.drive_file_rename_outline, color: AppTheme.primaryGreen),
                      ),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: specsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Specs / RAM / Storage / Condition *',
                        hintText: 'e.g. 256GB SSD 8GB RAM, Flawless condition...',
                        prefixIcon: Icon(Icons.memory_rounded, color: AppTheme.primaryGreen),
                      ),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Expected Buyback Value (₹) *',
                        hintText: 'e.g. 15000',
                        prefixIcon: Icon(Icons.currency_rupee, color: AppTheme.primaryGreen),
                      ),
                    ),
                    const SizedBox(height: 20),

                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) {
                          AppToast.show(ctx, 'Please enter device name');
                          return;
                        }
                        final price = double.tryParse(priceCtrl.text.trim()) ?? 10000.0;
                        Navigator.pop(ctx);

                        final virtualBrand = BrandModel(id: 0, name: selectedCat, slug: selectedCat.toLowerCase());
                        final virtualModel = PhoneModelItem(id: 0, name: name, slug: name.toLowerCase(), releaseYear: 2024);
                        final virtualVariant = StorageVariantModel(id: 0, storage: specsCtrl.text.trim(), basePrice: price, minPrice: 500.0);

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DeviceHealthCheckScreen(
                              brand: virtualBrand,
                              model: virtualModel,
                              variant: virtualVariant,
                              isCustomDevice: true,
                              customDeviceName: name,
                              customDeviceCategory: selectedCat,
                              customDeviceSpecs: specsCtrl.text.trim(),
                              customExpectedPrice: price,
                            ),
                          ),
                        );
                      },
                      child: const Text('Continue to Inspection', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _api.currentUser;
    final isAdmin = user?.isAdmin ?? false;
    final isAgent = user?.isAgent ?? false;
    final effectiveMode = isAdmin ? _adminViewMode : (isAgent ? 'AGENT' : 'CUSTOMER');

    // Strict Role-Based Screens
    Widget body;
    List<_NavTabItem> navTabs;

    if (effectiveMode == 'ADMIN') {
      if (_currentIndex >= 3) _currentIndex = 0;
      if (_currentIndex == 0) {
        body = const AdminPortalScreen(initialSection: AdminNavSection.overview);
      } else if (_currentIndex == 1) {
        body = const AdminPortalScreen(initialSection: AdminNavSection.operations);
      } else {
        body = _buildProfileContent(user);
      }

      navTabs = const [
        _NavTabItem(
          icon: Icons.admin_panel_settings_outlined,
          activeIcon: Icons.admin_panel_settings,
          label: 'Admin Desk',
        ),
        _NavTabItem(
          icon: Icons.receipt_long_outlined,
          activeIcon: Icons.receipt_long,
          label: 'Orders Matrix',
        ),
        _NavTabItem(
          icon: Icons.person_outline,
          activeIcon: Icons.person,
          label: 'Profile',
        ),
      ];
    } else if (effectiveMode == 'AGENT') {
      if (_currentIndex >= 3) _currentIndex = 0;
      if (_currentIndex == 0) {
        body = AgentDashboardScreen(
          onStartInspection: (order) {
            setState(() {
              _agentActiveSale = order;
              _currentIndex = 1;
            });
          },
        );
      } else if (_currentIndex == 1) {
        body = AgentInspectionScreen(initialSale: _agentActiveSale);
      } else {
        body = _buildProfileContent(user);
      }

      navTabs = const [
        _NavTabItem(
          icon: Icons.dashboard_outlined,
          activeIcon: Icons.dashboard_rounded,
          label: 'Queue & History',
        ),
        _NavTabItem(
          icon: Icons.fact_check_outlined,
          activeIcon: Icons.fact_check_rounded,
          label: 'Doorstep QC',
        ),
        _NavTabItem(
          icon: Icons.person_outline,
          activeIcon: Icons.person,
          label: 'Profile',
        ),
      ];
    } else {
      // Customer / Guest
      if (_currentIndex >= 4) _currentIndex = 0;
      if (_currentIndex == 0) {
        body = _buildHomeContent(user);
      } else if (_currentIndex == 1) {
        body = const TrackOrderScreen();
      } else if (_currentIndex == 2) {
        body = const CategorySelectionScreen();
      } else {
        body = _buildProfileContent(user);
      }

      navTabs = const [
        _NavTabItem(
          icon: Icons.home_outlined,
          activeIcon: Icons.home_filled,
          label: 'Home',
        ),
        _NavTabItem(
          icon: Icons.receipt_long_outlined,
          activeIcon: Icons.receipt_long,
          label: 'Track',
        ),
        _NavTabItem(
          icon: Icons.sell_outlined,
          activeIcon: Icons.sell,
          label: 'Sell Device',
        ),
        _NavTabItem(
          icon: Icons.person_outline,
          activeIcon: Icons.person,
          label: 'Profile',
        ),
      ];
    }

    PreferredSizeWidget? appBar;
    if (effectiveMode == 'ADMIN' || effectiveMode == 'AGENT') {
      if (_currentIndex == 2) {
        appBar = PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: ClipRRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: AppBar(
                backgroundColor: Colors.white.withOpacity(0.70),
                elevation: 0,
                title: Text(
                  effectiveMode == 'ADMIN' ? 'ZUNO · Admin Profile' : 'ZUNO · Agent Profile',
                  style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.headset_mic_rounded, color: AppTheme.primaryGreen),
                    tooltip: 'Support Help Desk',
                    onPressed: _showContactSupportModal,
                  ),
                  IconButton(
                    icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                    tooltip: 'Log Out',
                    onPressed: _confirmLogout,
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        appBar = null;
      }
    } else {
      if (_currentIndex == 1 || _currentIndex == 2) {
        appBar = null;
      } else {
        appBar = PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: ClipRRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.82),
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.85),
                      width: 1.5,
                    ),
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primaryGreen.withValues(alpha: 0.25),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.asset(
                                  'assets/images/zuno_logo.png',
                                  width: 32,
                                  height: 32,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'ZUNO',
                                  style: TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                    letterSpacing: 1.2,
                                    height: 1.0,
                                  ),
                                ),
                                Text(
                                  'BuyBack',
                                  style: TextStyle(
                                    color: AppTheme.primaryGreen,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Spacer(),
                        // Notification Center Bell Icon with Live Badge
                        ListenableBuilder(
                          listenable: AppNotificationService(),
                          builder: (context, _) {
                            if (!AppNotificationService().notificationsEnabled) {
                              return const SizedBox.shrink();
                            }
                            final unread = AppNotificationService().unreadCount;
                            return IconButton(
                              icon: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  const Icon(Icons.notifications_outlined, color: AppTheme.textPrimary, size: 22),
                                  if (unread > 0)
                                    Positioned(
                                      right: -2,
                                      top: -2,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: const BoxDecoration(
                                          color: Colors.redAccent,
                                          shape: BoxShape.circle,
                                        ),
                                        constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                                        child: Text(
                                          unread > 9 ? '9+' : '$unread',
                                          style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              tooltip: 'Notifications',
                              onPressed: () => NotificationCenterSheet.show(context),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.headset_mic_rounded, color: AppTheme.primaryGreen, size: 20),
                          tooltip: 'Support & Help Desk',
                          onPressed: _showContactSupportModal,
                        ),
                        const SizedBox(width: 4),
                        if (user == null)
                          InkWell(
                            onTap: _showAuth,
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: AppTheme.carbonDark,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppTheme.electricLime.withValues(alpha: 0.4)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.login_rounded, size: 15, color: AppTheme.electricLime),
                                  SizedBox(width: 5),
                                  Text(
                                    'Login',
                                    style: TextStyle(
                                      color: AppTheme.electricLime,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          PopupMenuButton<String>(
                            icon: CircleAvatar(
                              radius: 16,
                              backgroundColor: AppTheme.lightGreen,
                              child: Text(
                                user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U',
                                style: const TextStyle(
                                  color: AppTheme.primaryGreen,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            onSelected: (val) {
                              if (val == 'logout') {
                                _confirmLogout();
                              } else if (val == 'profile') {
                                setState(() => _currentIndex = 3);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                enabled: false,
                                child: Text(
                                  '${user.fullName} (${user.role})',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'profile',
                                child: Row(
                                  children: [
                                    Icon(Icons.person_outline, size: 16, color: AppTheme.primaryGreen),
                                    SizedBox(width: 8),
                                    Text('My Profile', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'logout',
                                child: Row(
                                  children: [
                                    Icon(Icons.logout_rounded, size: 16, color: Colors.red),
                                    SizedBox(width: 8),
                                    Text('Log Out', style: TextStyle(color: Colors.red, fontSize: 13, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      extendBody: true,
      appBar: appBar,
      body: GlassBackgroundMesh(child: body),
      bottomNavigationBar: _buildGlassBottomNav(navTabs),
    );
  }

  Widget _buildGlassBottomNav(List<_NavTabItem> items) {
    final activeIdx = _currentIndex.clamp(0, items.length - 1);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryGreen.withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.85),
                      Colors.white.withValues(alpha: 0.68),
                      AppTheme.lightGreen.withValues(alpha: 0.55),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.90),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: List.generate(items.length, (i) {
                    final item = items[i];
                    final isSelected = i == activeIdx;

                    return Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          AppTheme.triggerHaptic();
                          setState(() => _currentIndex = i);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            color: isSelected
                                ? AppTheme.primaryGreen.withValues(alpha: 0.14)
                                : Colors.transparent,
                            border: isSelected
                                ? Border.all(
                                    color: AppTheme.primaryGreen.withValues(alpha: 0.30),
                                    width: 1,
                                  )
                                : null,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isSelected ? item.activeIcon : item.icon,
                                size: 21,
                                color: isSelected ? AppTheme.primaryGreen : AppTheme.textSecondary,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                                  color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeContent(UserModel? user) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: RecellBrandLoader(message: 'Loading ZUNO BuyBack catalog...'),
        ),
      );
    }

    // CMS Hero Section
    final hero = _cmsSections.isNotEmpty
        ? _cmsSections.firstWhere(
            (s) => s.sectionType.toUpperCase() == 'HERO_CAROUSEL',
            orElse: () => _cmsSections.firstWhere(
              (s) => s.dataJson.containsKey('slides'),
              orElse: () => _cmsSections.first,
            ),
          )
        : null;

    return RefreshIndicator(
      color: AppTheme.primaryGreen,
      onRefresh: _loadInitialData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Promotional Hero Banner Carousel (Image or Text with 1200x480 Aspect Ratio)
            _buildPromotionalHeroCarousel(hero),

            const SizedBox(height: 20),

            if (_savedDraft != null) _buildResumeDraftCard(_savedDraft!),

            // 2. EXCLUSIVELY 2x2 CATEGORIES GRID (Like Reference Image)
            _buildBigCategoryGrid(),

            const SizedBox(height: 20),

            // 3. 2 QUICK SERVICE RECTANGLE BOXES (Instant Valuation, Track Pickup)
            _buildQuickActionBoxes(),

            const SizedBox(height: 22),

            // 4. AUTO-SCROLLING TOP BRANDS TICKER MARQUEE
            _buildAutoScrollingBrandsMarquee(),

            const SizedBox(height: 24),

            // 5. Trust & Certified Security Card
            GlassContainer(
              padding: const EdgeInsets.all(16),
              borderRadius: 22,
              child: const Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppTheme.lightGreen,
                    child: Icon(Icons.shield_outlined, color: AppTheme.primaryGreen),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '100% Certified Data Wipe',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Every device undergoes certified factory wipe upon doorstep physical handover.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 110),
          ],
        ),
      ),
    );
  }

  // ================= DYNAMIC CATEGORIES GRID DIRECTLY FROM DATABASE =================
  Widget _buildPromotionalHeroCarousel(CMSSectionModel? hero) {
    List<Map<String, dynamic>> rawSlides = [];
    if (hero != null && hero.dataJson['slides'] is List) {
      final list = hero.dataJson['slides'] as List;
      rawSlides = list
          .where((e) => e != null && e is Map)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((s) => s['is_active'] != false)
          .toList();
    }

    if (rawSlides.isEmpty) {
      final hasRootImage = hero != null &&
          hero.dataJson['image_base64'] != null &&
          hero.dataJson['image_base64'].toString().isNotEmpty;
      rawSlides = [
        {
          'type': hasRootImage ? 'IMAGE' : 'TEXT',
          'title': hero?.title ?? 'Sell Your Old Device',
          'subtitle': hero?.subtitle ?? 'Get the best value for your phone with instant doorstep payout.',
          'badge': hero?.dataJson['badge'] ?? 'ZUNO · BuyBack',
          'cta_text': 'Start Selling Now',
          'image_base64': hero?.dataJson['image_base64'] ?? '',
        }
      ];
    }

    return Column(
      children: [
        AspectRatio(
          aspectRatio: 2.5 / 1, // Matches 1200x480 admin banner ratio
          child: PageView.builder(
            controller: _heroPageController,
            itemCount: rawSlides.length,
            onPageChanged: (idx) {
              setState(() => _currentHeroSlide = idx);
            },
            itemBuilder: (ctx, index) {
              final slide = rawSlides[index];
              final imageStr = (slide['image_base64'] ?? slide['image_url'] ?? '').toString();
              final isImage = slide['type']?.toString().toUpperCase() == 'IMAGE' || imageStr.isNotEmpty;
              final bool isNetworkUrl = imageStr.startsWith('http://') || imageStr.startsWith('https://');
              final imageBytes = isNetworkUrl ? null : ImageHelper.decodeBase64(imageStr);

              if (isImage && (imageBytes != null || isNetworkUrl)) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isNetworkUrl)
                        Image.network(
                          imageStr,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: AppTheme.darkGreen,
                            alignment: Alignment.center,
                            child: const Icon(Icons.broken_image_rounded, color: Colors.white, size: 36),
                          ),
                        )
                      else
                        Image.memory(
                          imageBytes!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: AppTheme.darkGreen,
                            alignment: Alignment.center,
                            child: const Icon(Icons.broken_image_rounded, color: Colors.white, size: 36),
                          ),
                        ),
                      if (slide['title'] != null && slide['title'].toString().isNotEmpty)
                        Positioned(
                          bottom: 10,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.65),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white.withOpacity(0.2)),
                            ),
                            child: Text(
                              slide['title'].toString(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }

              // Text & Gradient Banner Slide (Clean, no 60 mins)
              final title = slide['title']?.toString() ?? 'Sell Your Old Phone';
              final subtitle = slide['subtitle']?.toString() ?? 'Instant doorstep valuation and payout.';
              final badge = slide['badge']?.toString() ?? 'ZUNO · BuyBack';

              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGlassGradient,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.carbonDark.withOpacity(0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 9,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.lightGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        // Carousel Dot Indicators
        if (rawSlides.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(rawSlides.length, (i) {
              final isCurrent = i == _currentHeroSlide;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: isCurrent ? 18 : 6,
                height: 5,
                decoration: BoxDecoration(
                  color: isCurrent ? AppTheme.primaryGreen : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(5),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildZunoCatalogueSkeleton() {
    return Column(
      children: [
        const Text(
          'EXCLUSIVELY',
          style: TextStyle(
            color: AppTheme.primaryGreen,
            fontWeight: FontWeight.w900,
            fontSize: 12,
            letterSpacing: 2.0,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'From Phones to Consoles, Sell It All on ZUNO!',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: AppTheme.carbonDark,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 16),
        // Pulsing ZUNO Brand Loader Banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.25), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryGreen.withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              const RecellBrandLoader(
                size: 56,
                message: 'Loading Device Catalogue...',
              ),
              const SizedBox(height: 4),
              const Text(
                'Fetching verified categories & live valuation rates',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2x2 Shimmer Skeleton Cards Placeholder
        GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.98,
          ),
          itemCount: 4,
          itemBuilder: (context, idx) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppTheme.lightGreen.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 80,
                        height: 14,
                        decoration: BoxDecoration(
                          color: AppTheme.canvas,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 50,
                        height: 10,
                        decoration: BoxDecoration(
                          color: AppTheme.canvas,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildBigCategoryGrid() {
    if (_categories.isEmpty) return _buildZunoCatalogueSkeleton();

    return Column(
      children: [
        const Text(
          'EXCLUSIVELY',
          style: TextStyle(
            color: AppTheme.primaryGreen,
            fontWeight: FontWeight.w900,
            fontSize: 12,
            letterSpacing: 2.0,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'From Phones to Consoles, Sell It All on ZUNO!',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: AppTheme.carbonDark,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.98,
          ),
          itemCount: _categories.length,
          itemBuilder: (context, idx) {
            final cat = _categories[idx];
            final row = idx ~/ 2;
            final col = idx % 2;
            final isDark = (row + col) % 2 == 0;

            return InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CategorySelectionScreen(selectedCategory: cat),
                  ),
                );
              },
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  gradient: isDark
                      ? const LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: [Color(0xFF283612), Color(0xFF14171A), Color(0xFF111315)],
                        )
                      : const LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: [Color(0xFFF2FCE2), Color(0xFFFFFFFF), Color(0xFFF9FDE8)],
                        ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: isDark
                        ? AppTheme.electricLime.withValues(alpha: 0.25)
                        : Colors.grey.shade200,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? AppTheme.carbonDark.withValues(alpha: 0.2)
                          : Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Builder(
                  builder: (_) {
                    final catBytes = (cat.imageBase64 != null && cat.imageBase64!.trim().isNotEmpty)
                        ? ImageHelper.decodeBase64(cat.imageBase64)
                        : null;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (catBytes != null)
                          ColoredBox(
                            color: Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 10, 10, 34),
                              child: Image.memory(
                                catBytes,
                                fit: BoxFit.contain,
                                alignment: Alignment.center,
                                gaplessPlayback: true,
                              ),
                            ),
                          )
                        else
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 24),
                              child: _buildCategoryGraphic(cat, isDark),
                            ),
                          ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: catBytes != null ? 0.18 : 0.05),
                                  Colors.black.withValues(alpha: catBytes != null ? 0.78 : (isDark ? 0.65 : 0.45)),
                                ],
                                stops: const [0.0, 0.5, 1.0],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 14,
                          right: 14,
                          bottom: 14,
                          child: Text(
                            cat.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: Colors.white,
                              letterSpacing: -0.2,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // ================= 2 QUICK SERVICE FEATURE RECTANGLES =================
  Widget _buildQuickActionBoxes() {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Expanded(
          child: _buildQuickRectangleCard(
            icon: Icons.smartphone_rounded,
            title: 'Instant Valuation',
            subtitle: 'Get 60s Live Quote',
            color: AppTheme.carbonDark,
            bgColor: AppTheme.electricLime,
            isDark: false,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CategorySelectionScreen()),
              );
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildQuickRectangleCard(
            icon: Icons.local_shipping_outlined,
            title: 'Track Pickup',
            subtitle: 'Live Status & Payout',
            color: AppTheme.electricLime,
            bgColor: const Color(0xFF283612),
            isDark: true,
            onTap: () {
              setState(() => _currentIndex = 1);
            },
          ),
        ),
        ],
      ),
    );
  }

  Widget _buildQuickRectangleCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required Color bgColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.carbonDark : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? AppTheme.electricLime.withValues(alpha: 0.25) : Colors.grey.shade200,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    softWrap: true,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      height: 1.25,
                      color: isDark ? Colors.white : AppTheme.carbonDark,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.grey.shade400 : AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: isDark ? AppTheme.electricLime : AppTheme.carbonDark,
            ),
          ],
        ),
      ),
    );
  }

  // ================= 4. AUTO-SCROLLING TOP BRANDS MARQUEE =================
  Widget _buildAutoScrollingBrandsMarquee() {
    if (_brands.isEmpty) return const SizedBox.shrink();

    // Multiply list so continuous loop is seamless
    final displayList = [..._brands, ..._brands, ..._brands];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Top Brands',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CategorySelectionScreen()),
                );
              },
              child: const Text('View All', style: TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 90,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notif) {
              if (notif is ScrollStartNotification) {
                _brandsAutoScrollTimer?.cancel();
              } else if (notif is ScrollEndNotification) {
                _startBrandsAutoScroll();
              }
              return false;
            },
            child: ListView.builder(
              controller: _brandsScrollController,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: displayList.length,
              itemBuilder: (context, idx) {
                final b = displayList[idx];
                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CategorySelectionScreen(initialBrandId: b.id),
                        ),
                      );
                    },
                    child: Container(
                      width: 82,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey.shade200),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.02),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: _buildBrandLogo(b),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            b.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color bgColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GlassContainer(
      padding: const EdgeInsets.all(12),
      borderRadius: 20,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bgColor.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: iconColor.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: AppTheme.textPrimary,
            ),
          ),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 10,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileContent(UserModel? user) {
    if (user == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: GlassContainer(
            padding: const EdgeInsets.all(24),
            borderRadius: BorderRadius.circular(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.account_circle_outlined, size: 64, color: AppTheme.primaryGreen),
                const SizedBox(height: 12),
                const Text(
                  'Welcome to ZUNO',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Sign in to manage orders, track payouts, or access role-based staff portals.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: _showAuth,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Sign In / Register', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          GlassContainer(
            padding: const EdgeInsets.all(20),
            borderRadius: BorderRadius.circular(24),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppTheme.primaryGreen.withOpacity(0.15),
                  child: Text(
                    user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.primaryGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.fullName.isNotEmpty ? user.fullName : user.email,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.email,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryGreen.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.3)),
                        ),
                        child: Text(
                          user.role,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.primaryGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Stored Customer Details Editor
          _ProfileDetailsCard(user: user, onSaved: () => setState(() {})),
          const SizedBox(height: 16),
          if (user.isAdmin) ...[
            GlassContainer(
              padding: const EdgeInsets.all(16),
              borderRadius: BorderRadius.circular(20),
              color: AppTheme.primaryGreen.withOpacity(0.08),
              border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.3)),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppTheme.primaryGreen, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Admin Central Desk', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppTheme.textPrimary)),
                        SizedBox(height: 2),
                        Text('Manage orders, field agents, payout approvals & catalog pricing rules.', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      _api.activeRoleView = 'ADMIN';
                      setState(() {
                        _adminViewMode = 'ADMIN';
                        _currentIndex = 0;
                      });
                    },
                    child: const Text('Open Desk', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GlassContainer(
              padding: const EdgeInsets.all(14),
              borderRadius: BorderRadius.circular(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.swap_horiz_rounded, color: AppTheme.primaryGreen, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Switch Role View (Admin Only)',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Act as Field Agent or browse live prices as a Customer.',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final entry in const [
                        ('ADMIN', 'Admin', Icons.admin_panel_settings_rounded),
                        ('AGENT', 'Agent', Icons.delivery_dining_rounded),
                        ('CUSTOMER', 'Customer', Icons.sell_rounded),
                      ])
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: entry.$1 == 'CUSTOMER' ? 0 : 8),
                            child: InkWell(
                              onTap: () {
                                _api.activeRoleView = entry.$1;
                                setState(() {
                                  _adminViewMode = entry.$1;
                                  _currentIndex = 0;
                                });
                                AppToast.show(context, 'Switched to ${entry.$2} View');
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                                decoration: BoxDecoration(
                                  color: _adminViewMode == entry.$1 ? AppTheme.primaryGreen : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: _adminViewMode == entry.$1 ? AppTheme.primaryGreen : Colors.grey.shade300,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      entry.$3,
                                      size: 18,
                                      color: _adminViewMode == entry.$1 ? Colors.white : AppTheme.textPrimary,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      entry.$2,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _adminViewMode == entry.$1 ? Colors.white : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          // 24x7 Support & Helpline Card
          GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: BorderRadius.circular(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.headset_mic_rounded, color: AppTheme.primaryGreen, size: 20),
                    SizedBox(width: 8),
                    Text('24x7 Customer & Agent Support', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary)),
                  ],
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => ContactLauncher.callHotline(context),
                  borderRadius: BorderRadius.circular(12),
                  child: Row(
                    children: [
                      const Icon(Icons.phone_rounded, size: 16, color: AppTheme.primaryGreen),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(ContactLauncher.displayPhone, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary)),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.phone_forwarded_rounded, size: 12),
                        label: const Text('Call', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () => ContactLauncher.callHotline(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => ContactLauncher.sendEmail(context),
                  borderRadius: BorderRadius.circular(12),
                  child: Row(
                    children: [
                      const Icon(Icons.email_outlined, size: 16, color: Color(0xFFD97706)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(ContactLauncher.email, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.textPrimary)),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.mail_outline_rounded, size: 12),
                        label: const Text('Mail', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () => ContactLauncher.sendEmail(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Change Password Option
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.key_rounded, color: Colors.amber.shade800, size: 20),
              ),
              title: const Text(
                'Change Password',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary),
              ),
              subtitle: const Text(
                'Update your login security password',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
              onTap: _showChangePasswordModal,
            ),
          ),
          const SizedBox(height: 12),

          Container(
            decoration: BoxDecoration(
              color: Colors.red.withOpacity(0.06),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.red.withOpacity(0.25), width: 1.2),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.logout_rounded, color: Colors.red, size: 20),
              ),
              title: const Text(
                'Log Out',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.w900, fontSize: 14),
              ),
              subtitle: const Text(
                'Safely disconnect this device from your ZUNO session',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.red),
              onTap: _confirmLogout,
            ),
          ),
          const SizedBox(height: 12),

          // Privacy Policy (Mandatory App Store 5.1.1 & Google Play Compliance)
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.lightGreen,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.privacy_tip_outlined, color: AppTheme.primaryGreen, size: 20),
              ),
              title: const Text('Privacy Policy', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary)),
              subtitle: const Text('Read how ZUNO handles and protects your data', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              trailing: const Icon(Icons.open_in_new_rounded, size: 16, color: AppTheme.primaryGreen),
              onTap: () => PrivacyPolicyModal.show(context),
            ),
          ),
          const SizedBox(height: 12),

          // Account Deletion (Mandatory Apple 5.1.1(v) & Google Play User Data Compliance)
          Container(
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.delete_outline_rounded, color: Colors.grey, size: 20),
              ),
              title: const Text('Delete Account', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87)),
              subtitle: const Text('Erase account data and personal records', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.grey),
              onTap: _confirmDeleteAccount,
            ),
          ),
          const SizedBox(height: 24),

          // Official Copyright & Version Footer
          Center(
            child: Column(
              children: [
                const Text(
                  'Copyrights reserved to 1103 TechStudios',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textSecondary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ZUNO BuyBack · Version 1.0.0',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 110),
        ],
      ),
    );
  }

  void _showChangePasswordModal() {
    final oldPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();
    bool loading = false;
    String error = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.96),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                border: Border.all(color: AppTheme.glassBorder, width: 1.5),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AppTheme.border,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.lightGreen,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.lock_reset_rounded, color: AppTheme.primaryGreen, size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Change Password',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                            ),
                            Text(
                              'Update your ZUNO login credentials',
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                error,
                                style: TextStyle(color: Colors.red.shade900, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: oldPassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Current Password *',
                        prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: newPassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'New Password * (Min 6 chars)',
                        prefixIcon: const Icon(Icons.key_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Confirm New Password *',
                        prefixIcon: const Icon(Icons.check_circle_outline_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 2,
                        ),
                        onPressed: loading
                            ? null
                            : () async {
                                final oldP = oldPassCtrl.text;
                                final newP = newPassCtrl.text.trim();
                                final confP = confirmPassCtrl.text.trim();

                                if (oldP.isEmpty) {
                                  setModalState(() => error = 'Please enter your current password');
                                  return;
                                }
                                if (newP.length < 6) {
                                  setModalState(() => error = 'New password must be at least 6 characters');
                                  return;
                                }
                                if (newP != confP) {
                                  setModalState(() => error = 'New passwords do not match');
                                  return;
                                }

                                setModalState(() {
                                  loading = true;
                                  error = '';
                                });

                                try {
                                  await _api.changePassword(oldPassword: oldP, newPassword: newP);
                                  if (mounted) {
                                    Navigator.pop(ctx);
                                    AppToast.show(context, '✓ Password changed successfully!', backgroundColor: AppTheme.primaryGreen);
                                  }
                                } catch (e) {
                                  setModalState(() {
                                    loading = false;
                                    error = e.toString().replaceAll('Exception: ', '');
                                  });
                                }
                              },
                        child: loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text(
                                'Update Password',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Logout', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text('Are you sure you want to log out from ZUNO?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              await _api.logout();
              if (mounted) {
                setState(() {
                  _currentIndex = 0;
                });
              }
            },
            child: const Text('Log Out', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteAccount() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
        content: const Text(
          'Are you sure you want to permanently delete your ZUNO account?\n\n'
          'All your personal data, default address, and saved profiles will be permanently erased. '
          'This action cannot be undone.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteAccount();
                if (mounted) {
                  setState(() {
                    _currentIndex = 0;
                  });
                  AppToast.show(context, 'Your ZUNO account has been deleted successfully.', backgroundColor: Colors.black87);
                }
              } catch (e) {
                if (mounted) {
                  AppToast.show(context, 'Failed to delete account: $e');
                }
              }
            },
            child: const Text('Delete Permanently', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showContactSupportModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.96),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border.all(color: AppTheme.glassBorder, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppTheme.border, borderRadius: BorderRadius.circular(10))),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.headset_mic_rounded, color: AppTheme.primaryGreen, size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ZUNO BuyBack Help Desk', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: AppTheme.textPrimary)),
                          SizedBox(height: 2),
                          Text('Doorstep Pickup Assistance & Dispatch Center', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                GlassContainer(
                  padding: const EdgeInsets.all(14),
                  borderRadius: BorderRadius.circular(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: AppTheme.lightGreen, borderRadius: BorderRadius.circular(10)),
                        child: const Icon(Icons.phone_in_talk_rounded, color: AppTheme.primaryGreen, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Customer & Agent Hotline', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(ContactLauncher.displayPhone, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppTheme.textPrimary)),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.phone_forwarded_rounded, size: 14),
                        label: const Text('Call', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () => ContactLauncher.callHotline(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassContainer(
                  padding: const EdgeInsets.all(14),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => ContactLauncher.sendEmail(context),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
                        child: const Icon(Icons.email_outlined, color: Color(0xFFD97706), size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Official Support Email', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(ContactLauncher.email, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary)),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.mail_outline_rounded, size: 14),
                        label: const Text('Mail', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () => ContactLauncher.sendEmail(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const Center(
                  child: Text('24x7 Doorstep Pickup Assistance & Dispute Resolution', style: TextStyle(fontSize: 10, color: AppTheme.textSecondary, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _getCategoryIcon(String iconName) {
    switch (iconName.toLowerCase()) {
      case 'tablet':
        return Icons.tablet_android;
      case 'laptop':
        return Icons.laptop_mac;
      case 'smartwatch':
      case 'watch':
        return Icons.watch;
      case 'dead':
        return Icons.phone_locked;
      default:
        return Icons.smartphone;
    }
  }

  Widget _buildCategoryGraphic(DeviceCategoryModel cat, bool isOther) {
    if (cat.imageBase64 != null && cat.imageBase64!.trim().isNotEmpty) {
      try {
        String base64Str = cat.imageBase64!.trim();
        if (base64Str.contains(',')) {
          base64Str = base64Str.split(',').last;
        }
        final bytes = base64Decode(base64Str);
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            width: 38,
            height: 38,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _fallbackCategoryIcon(cat, isOther),
          ),
        );
      } catch (_) {}
    }
    return _fallbackCategoryIcon(cat, isOther);
  }

  Widget _fallbackCategoryIcon(DeviceCategoryModel cat, bool isOther) {
    return Icon(
      isOther ? Icons.devices_other_rounded : _getCategoryIcon(cat.iconName),
      color: AppTheme.primaryGreen,
      size: 26,
    );
  }
}

class _ProfileDetailsCard extends StatefulWidget {
  final UserModel user;
  final VoidCallback onSaved;

  const _ProfileDetailsCard({required this.user, required this.onSaved});

  @override
  State<_ProfileDetailsCard> createState() => _ProfileDetailsCardState();
}

class _ProfileDetailsCardState extends State<_ProfileDetailsCard> {
  final ApiService _api = ApiService();
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _cityCtrl;
  late TextEditingController _pincodeCtrl;
  late TextEditingController _upiCtrl;

  bool _isSaving = false;
  bool _isExpanded = true;
  bool _pinLoading = false;
  Map<String, dynamic>? _pinInfo;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.user.fullName);
    _phoneCtrl = TextEditingController(text: widget.user.phone);
    final rawEmail = widget.user.email.trim();
    final isSyntheticEmail =
        rawEmail.endsWith('@zunobuyback.com') || rawEmail.endsWith('@dollyresell.com');
    _emailCtrl = TextEditingController(text: isSyntheticEmail ? '' : rawEmail);
    _addressCtrl = TextEditingController(text: widget.user.defaultAddress);
    _cityCtrl = TextEditingController(text: widget.user.city);
    _pincodeCtrl = TextEditingController(text: widget.user.pincode);
    _upiCtrl = TextEditingController(text: widget.user.defaultUpiId);
    if (widget.user.pincode.trim().length == 6) {
      _verifyProfilePincode(widget.user.pincode.trim());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _pincodeCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _verifyProfilePincode(String pin) async {
    final clean = pin.trim();
    if (clean.length != 6 || int.tryParse(clean) == null) {
      if (mounted) setState(() => _pinInfo = null);
      return;
    }
    if (mounted) setState(() => _pinLoading = true);
    final info = await _api.lookupPincode(clean);
    if (!mounted) return;
    setState(() {
      _pinLoading = false;
      _pinInfo = info;
      if (info != null && info['valid'] == true) {
        final city = (info['city'] ?? '').toString().trim();
        if (city.isNotEmpty) {
          _cityCtrl.text = city;
        }
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final pin = _pincodeCtrl.text.trim();
    if (_pinInfo == null || _pinInfo!['pincode']?.toString() != pin) {
      await _verifyProfilePincode(pin);
    }
    if (_pinInfo == null || _pinInfo!['valid'] != true) {
      if (mounted) {
        AppToast.show(context, 'Please enter a valid 6-digit Indian pincode.', backgroundColor: Colors.red.shade700);
      }
      return;
    }
    if (_pinInfo!['serviceable'] == false) {
      if (mounted) {
        AppToast.show(
          context,
          (_pinInfo!['message'] ?? 'Sorry, doorstep pickup is not available for this pincode.').toString(),
          backgroundColor: Colors.red.shade700,
        );
      }
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _api.updateProfile({
        'full_name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim().toLowerCase(),
        'default_address': _addressCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'pincode': pin,
        'default_upi_id': _upiCtrl.text.trim(),
      });
      widget.onSaved();
      if (mounted) {
        AppToast.show(context, '✓ Profile & Doorstep Details saved to DB! Auto-applied to future bookings.', backgroundColor: AppTheme.primaryGreen);
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Failed to save profile: $e', backgroundColor: Colors.red.shade700);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      padding: const EdgeInsets.all(18),
      borderRadius: BorderRadius.circular(22),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryGreen.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.home_work_rounded, color: AppTheme.primaryGreen, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Doorstep Pickup & Payout Details',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary),
                      ),
                      Text(
                        'Stored in database & auto-applied on all future sell orders',
                        style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(_isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: AppTheme.primaryGreen),
                  onPressed: () => setState(() => _isExpanded = !_isExpanded),
                ),
              ],
            ),
            if (_isExpanded) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Full Name *',
                  prefixIcon: const Icon(Icons.person_outline_rounded, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.85),
                ),
                validator: (val) => val == null || val.trim().isEmpty ? 'Enter full name' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Mobile Number *',
                  prefixIcon: const Icon(Icons.phone_outlined, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.85),
                ),
                validator: (val) => val == null || val.trim().length < 10 ? 'Enter 10-digit number' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: 'Email Address *',
                  hintText: 'you@example.com',
                  prefixIcon: const Icon(Icons.email_outlined, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.85),
                ),
                validator: (val) {
                  final v = (val ?? '').trim();
                  if (v.isEmpty || !v.contains('@') || !v.contains('.')) {
                    return 'Enter valid email address';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _addressCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Default Doorstep Pickup Address *',
                  prefixIcon: const Icon(Icons.location_on_outlined, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.85),
                ),
                validator: (val) => val == null || val.trim().isEmpty ? 'Enter complete address' : null,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _cityCtrl,
                      decoration: InputDecoration(
                        labelText: 'City *',
                        prefixIcon: const Icon(Icons.location_city_rounded, color: AppTheme.primaryGreen, size: 20),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.85),
                      ),
                      validator: (val) => val == null || val.trim().isEmpty ? 'Enter city' : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _pincodeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      onChanged: _verifyProfilePincode,
                      decoration: InputDecoration(
                        labelText: 'Pincode *',
                        counterText: '',
                        prefixIcon: const Icon(Icons.pin_drop_outlined, color: AppTheme.primaryGreen, size: 20),
                        suffixIcon: _pinLoading
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : (_pinInfo != null
                                ? Icon(
                                    _pinInfo!['valid'] == true && _pinInfo!['serviceable'] != false
                                        ? Icons.verified_rounded
                                        : Icons.error_outline_rounded,
                                    color: _pinInfo!['valid'] == true && _pinInfo!['serviceable'] != false
                                        ? AppTheme.primaryGreen
                                        : Colors.red.shade600,
                                    size: 20,
                                  )
                                : null),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.85),
                      ),
                      validator: (val) => val == null || val.trim().length < 6 ? 'Enter 6-digit pincode' : null,
                    ),
                  ),
                ],
              ),
              if (_pinInfo != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (_pinInfo!['valid'] == true && _pinInfo!['serviceable'] != false)
                        ? AppTheme.primaryGreen.withOpacity(0.10)
                        : Colors.red.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _pinInfo!['valid'] == true
                        ? (_pinInfo!['serviceable'] == false
                            ? (_pinInfo!['message'] ?? 'Pickup not available for this pincode.').toString()
                            : 'Verified: ${(_pinInfo!['city'] ?? '').toString()}, ${(_pinInfo!['state'] ?? '').toString()}')
                        : (_pinInfo!['message'] ?? 'Invalid pincode').toString(),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: (_pinInfo!['valid'] == true && _pinInfo!['serviceable'] != false)
                          ? AppTheme.primaryGreen
                          : Colors.red.shade700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _upiCtrl,
                decoration: InputDecoration(
                  labelText: 'Default Instant UPI ID (e.g. name@okhdfcbank)',
                  prefixIcon: const Icon(Icons.account_balance_wallet_outlined, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.85),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isSaving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isSaving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                    _isSaving ? 'Saving to Database...' : 'Save Details to Database',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavTabItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const _NavTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
