import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../widgets/glass_container.dart';
import '../../widgets/model_overrides_sheet.dart';
import '../../utils/image_helper.dart';
import '../../utils/app_toast.dart';

class AdminCatalogPricingView extends StatefulWidget {
  final List<BrandModel> brands;
  final VoidCallback onRefresh;

  const AdminCatalogPricingView({
    super.key,
    required this.brands,
    required this.onRefresh,
  });

  @override
  State<AdminCatalogPricingView> createState() => _AdminCatalogPricingViewState();
}

class _AdminCatalogPricingViewState extends State<AdminCatalogPricingView> {
  final ApiService _api = ApiService();
  final ImagePicker _picker = ImagePicker();

  BrandModel? _selectedBrand;
  List<DeviceCategoryModel> _categories = [];
  List<SeriesModel> _brandSeries = [];
  SeriesModel? _selectedSeriesFilter;
  List<PhoneModelItem> _models = [];
  bool _isLoadingModels = false;
  String _searchQuery = '';

  int _currentPage = 1;
  int _totalPages = 1;
  int _totalCount = 0;
  bool _hasNext = false;
  bool _hasPrevious = false;
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _api.getDeviceCategories().then((cats) {
      if (mounted) setState(() => _categories = cats);
    }).catchError((_) {});
    if (widget.brands.isNotEmpty) {
      _selectedBrand = widget.brands.first;
      _loadModels(widget.brands.first, page: 1);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scrollController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSeriesForBrand(int brandId) async {
    try {
      final list = await _api.getSeries(brandId: brandId, forceRefresh: true);
      if (mounted && _selectedBrand?.id == brandId) {
        setState(() {
          _brandSeries = list;
          if (_selectedSeriesFilter != null &&
              !list.any((s) => s.id == _selectedSeriesFilter!.id)) {
            _selectedSeriesFilter = null;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _loadModels(BrandModel brand, {int page = 1, String? search, int? seriesId}) async {
    final brandChanged = _selectedBrand?.id != brand.id;
    final effectiveSeriesId = seriesId ?? (brandChanged ? null : _selectedSeriesFilter?.id);
    setState(() {
      _selectedBrand = brand;
      if (brandChanged) {
        _brandSeries = [];
        _selectedSeriesFilter = null;
      }
      _isLoadingModels = true;
      _currentPage = page;
    });
    if (brandChanged || _brandSeries.isEmpty) {
      _loadSeriesForBrand(brand.id);
    }
    try {
      final q = search ?? (_searchQuery.trim().isNotEmpty ? _searchQuery.trim() : null);
      var res = await _api.getModelsPaginated(
        brandId: brand.id,
        seriesId: effectiveSeriesId,
        page: page,
        pageSize: 10,
        search: q,
      );
      var items = res['items'] as List<PhoneModelItem>;
      var totalPages = res['total_pages'] as int;
      if (items.isEmpty && page > 1) {
        final fallbackPage = (page - 1).clamp(1, totalPages > 0 ? totalPages : 1);
        res = await _api.getModelsPaginated(
          brandId: brand.id,
          seriesId: effectiveSeriesId,
          page: fallbackPage,
          pageSize: 10,
          search: q,
        );
        items = res['items'] as List<PhoneModelItem>;
        totalPages = res['total_pages'] as int;
      }
      if (mounted) {
        setState(() {
          _models = items;
          _totalCount = res['total_count'] as int;
          _totalPages = totalPages;
          _currentPage = res['current_page'] as int;
          _hasNext = res['has_next'] as bool;
          _hasPrevious = res['has_previous'] as bool;
          _isLoadingModels = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingModels = false);
    }
  }

  Widget _buildImageCrawlSection({
    required String title,
    required TextEditingController searchCtrl,
    required String hintText,
    required bool isCrawling,
    required String? crawlError,
    required List<String> crawledThumbnails,
    required String? selectedBase64,
    required VoidCallback onSearch,
    required ValueChanged<String> onSelect,
    Widget? extraAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F8F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppTheme.darkGreen),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: searchCtrl,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: hintText,
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: isCrawling
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.travel_explore_rounded, size: 15),
                label: Text(isCrawling ? 'Crawling...' : 'Search', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                onPressed: isCrawling ? null : onSearch,
              ),
            ],
          ),
          if (extraAction != null) ...[
            const SizedBox(height: 8),
            extraAction,
          ],
          if (crawlError != null) ...[
            const SizedBox(height: 6),
            Text(crawlError, style: TextStyle(color: Colors.red.shade700, fontSize: 11, fontWeight: FontWeight.w700)),
          ],
          if (crawledThumbnails.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Tap a crawled image to select:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
            const SizedBox(height: 6),
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: crawledThumbnails.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final uri = crawledThumbnails[idx];
                  final decoded = ImageHelper.decodeBase64(uri);
                  final isSelected = selectedBase64 == uri;
                  return GestureDetector(
                    onTap: () => onSelect(uri),
                    child: Container(
                      width: 64,
                      height: 64,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected ? AppTheme.primaryGreen : Colors.grey.shade300,
                          width: isSelected ? 2.5 : 1,
                        ),
                      ),
                      child: decoded != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: Image.memory(decoded, fit: BoxFit.contain),
                            )
                          : const Icon(Icons.broken_image_outlined, size: 20),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ================= 1. BRAND CRUD =================
  void _showBrandModal([BrandModel? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String? base64Img = existing?.logoBase64;
    int? catId = existing?.categoryId ?? (_categories.isNotEmpty ? _categories.first.id : null);
    bool isSaving = false;
    bool catsRequested = false;
    final logoSearchCtrl = TextEditingController(
      text: existing != null ? '${existing.name} logo' : '',
    );
    bool isCrawling = false;
    String? crawlError;
    List<String> crawledThumbnails = [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          if (!catsRequested && _categories.isEmpty) {
            catsRequested = true;
            _api.getDeviceCategories().then((cats) {
              if (mounted) setState(() => _categories = cats);
              if (ctx.mounted) {
                setM(() {
                  catId ??= cats.isNotEmpty ? cats.first.id : null;
                });
              }
            }).catchError((_) {});
          }
          final effectiveCatId = _categories.any((c) => c.id == catId)
              ? catId
              : (_categories.isNotEmpty ? _categories.first.id : null);

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 14),
                  Text(existing == null ? 'Add New Brand' : 'Edit Brand: ${existing.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  const Text('Select category first, then brand name & logo', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  const SizedBox(height: 16),
                  const Text('Device Category *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveCatId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem<int?>(
                              value: c.id,
                              child: Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                    onChanged: (val) => setM(() => catId = val),
                  ),
                  const SizedBox(height: 12),
                  const Text('Brand Name *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'e.g. Apple, Samsung, OnePlus',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
                        child: base64Img != null && ImageHelper.decodeBase64(base64Img) != null
                            ? ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.memory(ImageHelper.decodeBase64(base64Img)!, fit: BoxFit.contain))
                            : const Icon(Icons.image, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.grey.shade200, foregroundColor: Colors.black87),
                        icon: const Icon(Icons.upload, size: 16),
                        label: Text(base64Img != null ? 'Change Logo' : 'Pick Logo', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final xfile = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 400);
                          if (xfile != null) {
                            final bytes = await xfile.readAsBytes();
                            final pathLower = xfile.path.toLowerCase();
                            final mime = pathLower.endsWith('.png') ? 'image/png' : (pathLower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
                            setM(() => base64Img = 'data:$mime;base64,${base64Encode(bytes)}');
                          }
                        },
                      ),
                      if (base64Img != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                          tooltip: 'Remove Logo',
                          onPressed: () => setM(() => base64Img = null),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildImageCrawlSection(
                    title: 'Crawl & Search Brand Logo',
                    searchCtrl: logoSearchCtrl,
                    hintText: 'e.g. Apple brand logo',
                    isCrawling: isCrawling,
                    crawlError: crawlError,
                    crawledThumbnails: crawledThumbnails,
                    selectedBase64: base64Img,
                    onSelect: (uri) => setM(() => base64Img = uri),
                    onSearch: () async {
                      final q = logoSearchCtrl.text.trim().isNotEmpty
                          ? logoSearchCtrl.text.trim()
                          : (nameCtrl.text.trim().isNotEmpty ? '${nameCtrl.text.trim()} logo' : '');
                      if (q.length < 2) {
                        setM(() => crawlError = 'Enter a brand name first.');
                        return;
                      }
                      logoSearchCtrl.text = q;
                      setM(() {
                        isCrawling = true;
                        crawlError = null;
                      });
                      try {
                        final res = await _api.aiSearchModelImages(q, limit: 6, kind: 'logo');
                        final imgs = (res['images'] as List? ?? [])
                            .map((e) => (e is Map ? e['image_base64'] : '')?.toString() ?? '')
                            .where((s) => s.isNotEmpty)
                            .toList();
                        setM(() {
                          isCrawling = false;
                          crawledThumbnails = imgs;
                          if (imgs.isEmpty) crawlError = 'No clean logo images found.';
                        });
                      } catch (e) {
                        setM(() {
                          isCrawling = false;
                          crawlError = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty || effectiveCatId == null) return;
                              setM(() => isSaving = true);
                              try {
                                if (existing == null) {
                                  await _api.createBrand({
                                    'name': name,
                                    'slug': name.toLowerCase().replaceAll(' ', '-'),
                                    'category': effectiveCatId,
                                    if (base64Img != null) 'logo_base64': base64Img,
                                  });
                                } else {
                                  await _api.updateBrand(existing.id, {
                                    'name': name,
                                    'category': effectiveCatId,
                                    'logo_base64': base64Img ?? '',
                                  });
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                widget.onRefresh();
                              } catch (e) {
                                setM(() => isSaving = false);
                                if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                              }
                            },
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(existing == null ? 'Create Brand' : 'Save Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteBrand(BrandModel brand) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${brand.name}?'),
        content: const Text('This will remove the brand and hide all associated models. Are you sure?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteBrand(brand.id);
                widget.onRefresh();
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ================= 2. CATEGORY CRUD =================
  void _showCategoryModal() {
    final nameCtrl = TextEditingController();
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              const Text('Add Device Category', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const Text('e.g. Mobile, Tablet, Laptop, Smartwatch', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
              const SizedBox(height: 16),
              const Text('Category Name', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g. Smartwatch, Dead Phone',
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) return;
                          setM(() => isSaving = true);
                          try {
                            await _api.createDeviceCategory({
                              'name': name,
                              'slug': name.toLowerCase().replaceAll(' ', '-'),
                              'icon_name': 'devices',
                            });
                            if (ctx.mounted) Navigator.pop(ctx);
                            widget.onRefresh();
                          } catch (e) {
                            setM(() => isSaving = false);
                            if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                          }
                        },
                  child: isSaving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Add Category', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  // ================= 3. SERIES CRUD =================
  void _showSeriesModal([SeriesModel? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    int? selectedBrandId = existing?.brandId ?? _selectedBrand?.id ?? (widget.brands.isNotEmpty ? widget.brands.first.id : null);
    final initialBrand = widget.brands.where((b) => b.id == selectedBrandId).firstOrNull;
    int? selectedCatId = initialBrand?.categoryId ?? (_categories.isNotEmpty ? _categories.first.id : null);
    bool isSaving = false;
    bool catsRequested = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          if (!catsRequested && _categories.isEmpty) {
            catsRequested = true;
            _api.getDeviceCategories().then((cats) {
              if (mounted) setState(() => _categories = cats);
              if (ctx.mounted) {
                setM(() {
                  selectedCatId ??= cats.isNotEmpty ? cats.first.id : null;
                });
              }
            }).catchError((_) {});
          }
          final effectiveCatId = _categories.any((c) => c.id == selectedCatId)
              ? selectedCatId
              : (_categories.isNotEmpty ? _categories.first.id : null);
          final catBrands = effectiveCatId != null
              ? widget.brands.where((b) => b.categoryId == effectiveCatId).toList()
              : widget.brands;
          final effectiveBrands = catBrands.isNotEmpty ? catBrands : widget.brands;
          final effectiveBrandId = effectiveBrands.any((b) => b.id == selectedBrandId)
              ? selectedBrandId
              : (effectiveBrands.isNotEmpty ? effectiveBrands.first.id : null);

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 14),
                  Text(existing == null ? 'Add Device Series' : 'Edit Series: ${existing.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  const Text('Select category first, then brand, then series name', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  const SizedBox(height: 16),
                  const Text('Device Category *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveCatId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem<int?>(
                              value: c.id,
                              child: Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                    onChanged: (val) {
                      setM(() {
                        selectedCatId = val;
                        final filtered = widget.brands.where((b) => b.categoryId == val).toList();
                        if (filtered.isNotEmpty) {
                          selectedBrandId = filtered.first.id;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Brand *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveBrandId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                    items: effectiveBrands
                        .map((b) => DropdownMenuItem<int?>(
                              value: b.id,
                              child: Text(b.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                    onChanged: (val) => setM(() => selectedBrandId = val),
                  ),
                  const SizedBox(height: 12),
                  const Text('Series Name *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'e.g. Galaxy S Series, Nord Series',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty || effectiveBrandId == null) return;
                              setM(() => isSaving = true);
                              try {
                                if (existing == null) {
                                  await _api.createSeries({
                                    'name': name,
                                    'brand': effectiveBrandId,
                                  });
                                } else {
                                  await _api.updateSeries(existing.id, {
                                    'name': name,
                                    'brand': effectiveBrandId,
                                  });
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                final targetBrand = widget.brands.where((b) => b.id == effectiveBrandId).firstOrNull ?? _selectedBrand;
                                if (targetBrand != null) {
                                  await _loadSeriesForBrand(targetBrand.id);
                                  _loadModels(targetBrand, page: 1);
                                }
                              } catch (e) {
                                setM(() => isSaving = false);
                                if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                              }
                            },
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(existing == null ? 'Add Series' : 'Save Series Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteSeries(SeriesModel series) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${series.name}?'),
        content: const Text('Models inside this series will be deleted or unlinked. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteSeries(series.id);
                if (_selectedSeriesFilter?.id == series.id) {
                  _selectedSeriesFilter = null;
                }
                if (_selectedBrand != null) {
                  await _loadSeriesForBrand(_selectedBrand!.id);
                  _loadModels(_selectedBrand!, page: 1);
                }
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ================= 4. MODEL CRUD =================
  void _showModelModal([PhoneModelItem? existing]) {
    if (_selectedBrand == null) return;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final yearCtrl = TextEditingController(text: (existing?.releaseYear ?? DateTime.now().year).toString());
    String? base64Img = existing?.imageBase64;
    var previewBytes = base64Img != null ? ImageHelper.decodeBase64(base64Img) : null;
    bool imageChanged = false;
    int? selectedBrandId = existing?.brandId ?? _selectedBrand?.id ?? (widget.brands.isNotEmpty ? widget.brands.first.id : null);
    final initialBrand = widget.brands.where((b) => b.id == selectedBrandId).firstOrNull;
    int? selectedCatId = initialBrand?.categoryId ?? (_categories.isNotEmpty ? _categories.first.id : null);
    int? selectedSeriesId = existing?.seriesId ?? _selectedSeriesFilter?.id;
    List<SeriesModel> brandSeries = [];
    bool loadingSeries = true;
    int? loadedSeriesForBrandId;
    bool catsRequested = false;
    bool isSaving = false;
    final imgSearchCtrl = TextEditingController(
      text: '${initialBrand?.name ?? _selectedBrand?.name ?? ''} ${existing?.name ?? ''}'.trim(),
    );
    bool isCrawling = false;
    bool isAiVerifying = false;
    String? crawlError;
    List<String> crawledThumbnails = [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          if (!catsRequested && _categories.isEmpty) {
            catsRequested = true;
            _api.getDeviceCategories().then((cats) {
              if (mounted) setState(() => _categories = cats);
              if (ctx.mounted) {
                setM(() {
                  selectedCatId ??= cats.isNotEmpty ? cats.first.id : null;
                });
              }
            }).catchError((_) {});
          }
          final effectiveCatId = _categories.any((c) => c.id == selectedCatId)
              ? selectedCatId
              : (_categories.isNotEmpty ? _categories.first.id : null);
          final catBrands = effectiveCatId != null
              ? widget.brands.where((b) => b.categoryId == effectiveCatId).toList()
              : widget.brands;
          final effectiveBrands = catBrands.isNotEmpty ? catBrands : widget.brands;
          final effectiveBrandId = effectiveBrands.any((b) => b.id == selectedBrandId)
              ? selectedBrandId
              : (effectiveBrands.isNotEmpty ? effectiveBrands.first.id : null);
          final activeBrandObj = effectiveBrands.where((b) => b.id == effectiveBrandId).firstOrNull;

          if (effectiveBrandId != null && loadedSeriesForBrandId != effectiveBrandId) {
            loadedSeriesForBrandId = effectiveBrandId;
            loadingSeries = true;
            _api.getSeries(brandId: effectiveBrandId, forceRefresh: true).then((list) {
              if (ctx.mounted) {
                setM(() {
                  brandSeries = list;
                  loadingSeries = false;
                });
              }
            }).catchError((_) {
              if (ctx.mounted) setM(() => loadingSeries = false);
            });
          }
          final effectiveSeriesValue =
              brandSeries.any((s) => s.id == selectedSeriesId) ? selectedSeriesId : null;

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 14),
                  Text(existing == null ? 'Add Device Model' : 'Edit Model: ${existing.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  const SizedBox(height: 16),
                  const Text('Device Category *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveCatId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem<int?>(
                              value: c.id,
                              child: Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                    onChanged: (val) {
                      setM(() {
                        selectedCatId = val;
                        final filtered = widget.brands.where((b) => b.categoryId == val).toList();
                        if (filtered.isNotEmpty) {
                          selectedBrandId = filtered.first.id;
                          selectedSeriesId = null;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Brand *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveBrandId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                    items: effectiveBrands
                        .map((b) => DropdownMenuItem<int?>(
                              value: b.id,
                              child: Text(b.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                    onChanged: (val) {
                      setM(() {
                        selectedBrandId = val;
                        selectedSeriesId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Brand Series (Optional)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: effectiveSeriesValue,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      suffixIcon: loadingSeries
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : null,
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('No Series Grouping', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      ...brandSeries.map(
                        (s) => DropdownMenuItem<int?>(
                          value: s.id,
                          child: Text(s.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                    onChanged: (val) => setM(() => selectedSeriesId = val),
                  ),
                  const SizedBox(height: 12),
                  const Text('Model Name', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g. iPhone 15 Pro Max, Galaxy S24 Ultra',
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
                    child: previewBytes != null
                        ? ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.memory(previewBytes!, fit: BoxFit.contain, gaplessPlayback: true))
                        : const Icon(Icons.phone_android, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.grey.shade200, foregroundColor: Colors.black87),
                    icon: const Icon(Icons.upload, size: 16),
                    label: Text(base64Img != null ? 'Change Picture' : 'Pick Picture', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () async {
                      final xfile = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 600);
                      if (xfile != null) {
                        final bytes = await xfile.readAsBytes();
                        final pathLower = xfile.path.toLowerCase();
                        final mime = pathLower.endsWith('.png') ? 'image/png' : (pathLower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
                        final uri = 'data:$mime;base64,${base64Encode(bytes)}';
                        setM(() {
                          base64Img = uri;
                          previewBytes = bytes;
                          imageChanged = true;
                        });
                      }
                    },
                  ),
                  if (base64Img != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                      tooltip: 'Remove Picture',
                      onPressed: () => setM(() {
                        base64Img = null;
                        previewBytes = null;
                        imageChanged = true;
                      }),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _buildImageCrawlSection(
                title: 'Crawl & Search Product Image',
                searchCtrl: imgSearchCtrl,
                hintText: 'Search e.g. Apple iPhone 16',
                isCrawling: isCrawling,
                crawlError: crawlError,
                crawledThumbnails: crawledThumbnails,
                selectedBase64: base64Img,
                onSelect: (uri) => setM(() {
                  base64Img = uri;
                  previewBytes = ImageHelper.decodeBase64(uri);
                  imageChanged = true;
                }),
                onSearch: () async {
                  final q = imgSearchCtrl.text.trim().isNotEmpty
                      ? imgSearchCtrl.text.trim()
                      : '${activeBrandObj?.name ?? _selectedBrand?.name ?? ''} ${nameCtrl.text.trim()}'.trim();
                  if (q.length < 2) {
                    setM(() => crawlError = 'Enter a model name first.');
                    return;
                  }
                  imgSearchCtrl.text = q;
                  setM(() {
                    isCrawling = true;
                    crawlError = null;
                  });
                  try {
                    final res = await _api.aiSearchModelImages(q, limit: 6);
                    final imgs = (res['images'] as List? ?? [])
                        .map((e) => (e is Map ? e['image_base64'] : '')?.toString() ?? '')
                        .where((s) => s.isNotEmpty)
                        .toList();
                    setM(() {
                      isCrawling = false;
                      crawledThumbnails = imgs;
                      if (imgs.isEmpty) crawlError = 'No clean product images found.';
                    });
                  } catch (e) {
                    setM(() {
                      isCrawling = false;
                      crawlError = e.toString().replaceFirst('Exception: ', '');
                    });
                  }
                },
                extraAction: existing != null
                    ? SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.darkGreen,
                            side: BorderSide(color: AppTheme.primaryGreen.withValues(alpha: 0.45)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: isAiVerifying
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.auto_awesome_rounded, size: 15),
                          label: Text(
                            isAiVerifying ? 'AI Verifying Best Photo...' : 'AI Auto-Verify & Apply Best',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                          onPressed: isAiVerifying
                              ? null
                              : () async {
                                  setM(() {
                                    isAiVerifying = true;
                                    crawlError = null;
                                  });
                                  try {
                                    final res = await _api.aiCheckModelImage(existing.id, force: true);
                                    final b64 = res['image_base64']?.toString() ?? '';
                                    setM(() {
                                      isAiVerifying = false;
                                      if (b64.isNotEmpty) base64Img = b64;
                                    });
                                    if (mounted && _selectedBrand != null) {
                                      _loadModels(_selectedBrand!, page: _currentPage);
                                    }
                                  } catch (e) {
                                    setM(() {
                                      isAiVerifying = false;
                                      crawlError = e.toString().replaceFirst('Exception: ', '');
                                    });
                                  }
                                },
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty || effectiveBrandId == null) return;
                          final yr = int.tryParse(yearCtrl.text) ?? DateTime.now().year;
                          setM(() => isSaving = true);
                          try {
                            if (existing == null) {
                              await _api.createPhoneModel({
                                'name': name,
                                'brand': effectiveBrandId,
                                'series': effectiveSeriesValue,
                                'release_year': yr,
                                if (base64Img != null) 'image_base64': base64Img,
                              });
                            } else {
                              await _api.updatePhoneModel(existing.id, {
                                'name': name,
                                'brand': effectiveBrandId,
                                'series': effectiveSeriesValue,
                                'release_year': yr,
                                if (imageChanged) 'image_base64': base64Img ?? '',
                              });
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            final targetBrand = widget.brands.where((b) => b.id == effectiveBrandId).firstOrNull ?? _selectedBrand;
                            if (targetBrand != null) {
                              final stayOnPage = existing != null && targetBrand.id == _selectedBrand?.id;
                              _loadModels(targetBrand, page: stayOnPage ? _currentPage : 1);
                            }
                          } catch (e) {
                            setM(() => isSaving = false);
                            if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                          }
                        },
                  child: isSaving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text(existing == null ? 'Create Model' : 'Save Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteModel(PhoneModelItem model) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${model.name}?'),
        content: const Text('This will delete the model and all its storage variants. Proceed?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deletePhoneModel(model.id);
                if (_selectedBrand != null) _loadModels(_selectedBrand!, page: _currentPage);
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ================= 5. VARIANT CRUD =================
  void _showAddVariantModal(PhoneModelItem model) {
    final storageCtrl = TextEditingController();
    final ramCtrl = TextEditingController();
    final mintCtrl = TextEditingController();
    final minCtrl = TextEditingController();
    bool isSaving = false;
    String? modalError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              Text('Add Storage Variant · ${model.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: storageCtrl,
                      decoration: InputDecoration(
                        labelText: 'Storage (e.g. 128GB, 256GB)',
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: ramCtrl,
                      decoration: InputDecoration(
                        labelText: 'RAM (e.g. 8GB)',
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: mintCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Mint Price (Top Flawless Offer) (₹)',
                  prefixIcon: const Icon(Icons.star_rounded, color: AppTheme.primaryGreen),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: minCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Min Price (Floor Offer) (₹)',
                  prefixIcon: const Icon(Icons.currency_rupee, color: Colors.orange),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 14),
              if (modalError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade300),
                  ),
                  child: Text(
                    modalError!,
                    style: TextStyle(color: Colors.red.shade800, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final storage = storageCtrl.text.trim();
                          final mint = double.tryParse(mintCtrl.text.trim()) ?? 0.0;
                          final minP = double.tryParse(minCtrl.text.trim()) ?? 500.0;
                          if (storage.isEmpty || mint <= 0) {
                            setM(() => modalError = 'Please enter a valid Storage and Mint Price.');
                            return;
                          }
                          if (minP > mint) {
                            setM(() => modalError = 'Min Price cannot exceed Mint Price.');
                            return;
                          }
                          setM(() {
                            modalError = null;
                            isSaving = true;
                          });
                          try {
                            await _api.createVariant({
                              'model': model.id,
                              'storage': storage,
                              'ram': ramCtrl.text.trim(),
                              'base_price': mint,
                              'min_price': minP,
                            });
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (_selectedBrand != null) _loadModels(_selectedBrand!, page: _currentPage);
                          } catch (e) {
                            setM(() {
                              isSaving = false;
                              modalError = 'Error: $e';
                            });
                          }
                        },
                  child: isSaving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Add Storage Variant', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDeleteVariant(PhoneModelItem model, StorageVariantModel variant) {
    final variantLabel = (variant.ram != null && variant.ram!.trim().isNotEmpty)
        ? '${variant.ram!.trim()} / ${variant.storage}'
        : variant.storage;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $variantLabel?'),
        content: Text('Delete "$variantLabel" variant from ${model.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteVariant(variant.id);
                if (_selectedBrand != null) _loadModels(_selectedBrand!, page: _currentPage);
                if (mounted) AppToast.show(context, 'Variant deleted', backgroundColor: AppTheme.darkGreen);
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showVariantPriceModal(PhoneModelItem model, StorageVariantModel variant) {
    final mintController = TextEditingController(text: variant.basePrice.toStringAsFixed(0));
    final minController = TextEditingController(text: variant.minPrice.toStringAsFixed(0));
    bool isSaving = false;
    bool isAiLoading = false;
    Map<String, dynamic>? aiSuggestion;
    String? modalError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${model.name} (${(variant.ram != null && variant.ram!.trim().isNotEmpty) ? '${variant.ram!.trim()} / ${variant.storage}' : variant.storage})',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                        ),
                        const Text('Manage Buyback Offer Prices', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    tooltip: 'Delete Variant',
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmDeleteVariant(model, variant);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Mint Price (Top Flawless Offer) (₹)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: isAiLoading
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 14, color: Color(0xFFA3E635)),
                    label: Text(
                      isAiLoading ? 'Analyzing...' : 'AI Suggest Mint & Min',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                    onPressed: isAiLoading
                        ? null
                        : () async {
                            final brandName = (_selectedBrand?.name ?? '').trim();
                            if (_categories.isEmpty) {
                              try {
                                _categories = await _api.getDeviceCategories();
                              } catch (_) {}
                            }
                            final catId = _selectedBrand?.categoryId;
                            final matchedCats = catId != null
                                ? _categories.where((c) => c.id == catId).toList()
                                : <DeviceCategoryModel>[];
                            final categoryName = matchedCats.isNotEmpty ? matchedCats.first.name.trim() : '';
                            final storageSpec = variant.storage.trim();
                            if (brandName.isEmpty || categoryName.isEmpty || model.name.trim().isEmpty || storageSpec.isEmpty) {
                              setMState(() => modalError = 'Category, brand, model, and storage spec are required.');
                              return;
                            }
                            setMState(() {
                              isAiLoading = true;
                              modalError = null;
                              aiSuggestion = null;
                            });
                            try {
                              final res = await _api.aiSuggestPrices(
                                brandName: brandName,
                                modelName: model.name.trim(),
                                categoryName: categoryName,
                                storageSpec: storageSpec,
                                currentMintPrice: double.tryParse(mintController.text.trim()),
                                currentMinPrice: double.tryParse(minController.text.trim()),
                              );
                              setMState(() {
                                isAiLoading = false;
                                aiSuggestion = res;
                              });
                            } catch (e) {
                              setMState(() {
                                isAiLoading = false;
                                modalError = e.toString().replaceFirst('Exception: ', '');
                              });
                            }
                          },
                  ),
                ],
              ),
              if (aiSuggestion != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'AI Suggestion · ${(aiSuggestion!['model_used'] ?? '').toString()}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppTheme.darkGreen),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Mint: ₹${aiSuggestion!['mint_price']}  |  Min: ₹${aiSuggestion!['min_price']}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                      ),
                      if ((aiSuggestion!['reason'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          aiSuggestion!['reason'].toString(),
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setMState(() => aiSuggestion = null),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Dismiss', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryGreen,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onPressed: () {
                                mintController.text = aiSuggestion!['mint_price'].toString();
                                minController.text = aiSuggestion!['min_price'].toString();
                                setMState(() => aiSuggestion = null);
                              },
                              child: const Text('Confirm & Apply', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: mintController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.star_rounded, color: AppTheme.primaryGreen, size: 20),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Min Price (Floor Offer) (₹)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                controller: minController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.currency_rupee, color: Colors.orange, size: 20),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 14),
              if (modalError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade300),
                  ),
                  child: Text(
                    modalError!,
                    style: TextStyle(color: Colors.red.shade800, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final newMint = double.tryParse(mintController.text.trim()) ?? 0.0;
                          final newMin = double.tryParse(minController.text.trim()) ?? 0.0;
                          if (newMint <= 0) {
                            setMState(() => modalError = 'Please enter a valid Mint Price.');
                            return;
                          }
                          if (newMin > newMint) {
                            setMState(() => modalError = 'Min Price cannot exceed Mint Price.');
                            return;
                          }

                          setMState(() {
                            modalError = null;
                            isSaving = true;
                          });
                          try {
                            await _api.updateStorageVariant(variant.id, basePrice: newMint, minPrice: newMin);
                            if (mounted && _selectedBrand != null) {
                              _loadModels(_selectedBrand!, page: _currentPage);
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              AppToast.show(context, 'Updated ${variant.storage}: Mint ₹${newMint.toStringAsFixed(0)} · Min ₹${newMin.toStringAsFixed(0)}', backgroundColor: AppTheme.darkGreen);
                            }
                          } catch (e) {
                            setMState(() {
                              isSaving = false;
                              modalError = 'Error updating price: $e';
                            });
                          }
                        },
                  child: isSaving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Save & Update Live Price', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Top Quick Actions bar for Categories, Series, Brands
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.add_circle, size: 16, color: AppTheme.primaryGreen),
                        label: const Text('+ Brand', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                        onPressed: () => _showBrandModal(),
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.category, size: 16, color: Colors.blue),
                        label: const Text('+ Category', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                        onPressed: _showCategoryModal,
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.layers, size: 16, color: Colors.purple),
                        label: const Text('+ Series', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                        onPressed: () => _showSeriesModal(),
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.phone_iphone, size: 16, color: Colors.teal),
                        label: const Text('+ Model', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                        onPressed: () => _showModelModal(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Brand selector horizontal list
        Container(
          color: Colors.white,
          height: 52,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            itemCount: widget.brands.length,
            itemBuilder: (ctx, idx) {
              final b = widget.brands[idx];
              final isSel = _selectedBrand?.id == b.id;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(b.name),
                  selected: isSel,
                  selectedColor: AppTheme.lightGreen,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: isSel ? FontWeight.w900 : FontWeight.w600,
                    color: isSel ? AppTheme.darkGreen : AppTheme.textSecondary,
                  ),
                  onSelected: (_) {
                    _searchCtrl.clear();
                    _searchQuery = '';
                    _loadModels(b, page: 1);
                  },
                ),
              );
            },
          ),
        ),
        if (_selectedBrand != null)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Row(
              children: [
                Text(
                  'Selected: ${_selectedBrand!.name}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => ModelOverridesSheet.showBrand(
                    context,
                    brandId: _selectedBrand!.id,
                    brandName: _selectedBrand!.name,
                  ),
                  icon: Icon(Icons.tune_rounded, size: 15, color: Colors.amber.shade900),
                  label: Text('Brand %', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.amber.shade900)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.amber.shade100,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: () => _showBrandModal(_selectedBrand!),
                  icon: const Icon(Icons.edit_rounded, size: 15, color: AppTheme.darkGreen),
                  label: const Text('Edit Brand', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: AppTheme.lightGreen,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () => _confirmDeleteBrand(_selectedBrand!),
                  icon: const Icon(Icons.delete_outline, size: 15, color: Colors.red),
                  label: const Text('Delete', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.red)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.red.shade50,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),

        // Series selector horizontal list with Edit / Delete actions
        if (_selectedBrand != null && _brandSeries.isNotEmpty)
          Container(
            color: Colors.white,
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('All Series'),
                    selected: _selectedSeriesFilter == null,
                    selectedColor: Colors.purple.shade50,
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: _selectedSeriesFilter == null ? FontWeight.w900 : FontWeight.w600,
                      color: _selectedSeriesFilter == null ? Colors.purple.shade900 : AppTheme.textSecondary,
                    ),
                    onSelected: (_) {
                      setState(() => _selectedSeriesFilter = null);
                      _loadModels(_selectedBrand!, page: 1);
                    },
                  ),
                ),
                ..._brandSeries.map((s) {
                  final isSeriesSel = _selectedSeriesFilter?.id == s.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.name),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () => _showSeriesModal(s),
                            child: Icon(Icons.edit, size: 12, color: isSeriesSel ? Colors.purple.shade900 : Colors.grey.shade600),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () => _confirmDeleteSeries(s),
                            child: const Icon(Icons.close, size: 12, color: Colors.red),
                          ),
                        ],
                      ),
                      selected: isSeriesSel,
                      selectedColor: Colors.purple.shade50,
                      labelStyle: TextStyle(
                        fontSize: 11,
                        fontWeight: isSeriesSel ? FontWeight.w900 : FontWeight.w600,
                        color: isSeriesSel ? Colors.purple.shade900 : AppTheme.textSecondary,
                      ),
                      onSelected: (_) {
                        setState(() => _selectedSeriesFilter = s);
                        _loadModels(_selectedBrand!, page: 1, seriesId: s.id);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),

        // Search bar
        if (_selectedBrand != null)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            color: Colors.white,
            child: TextField(
              controller: _searchCtrl,
              onChanged: (val) {
                setState(() => _searchQuery = val);
                _debounceTimer?.cancel();
                _debounceTimer = Timer(const Duration(milliseconds: 300), () {
                  if (_selectedBrand != null) {
                    _loadModels(_selectedBrand!, page: 1, search: val);
                  }
                });
              },
              decoration: InputDecoration(
                hintText: 'Search ${_selectedBrand!.name} models...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                          if (_selectedBrand != null) {
                            _loadModels(_selectedBrand!, page: 1, search: '');
                          }
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.grey.shade100,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),

        // Models list with expandable variants and Add Variant button
        Expanded(
          child: _selectedBrand == null
              ? const Center(child: Text('Select a brand above to manage pricing', style: TextStyle(color: AppTheme.textSecondary, fontWeight: FontWeight.bold)))
              : _isLoadingModels
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryGreen))
                  : _models.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('No models configured for ${_selectedBrand!.name}'),
                              const SizedBox(height: 8),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add First Model'),
                                onPressed: () => _showModelModal(),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
                          itemCount: _models.length + (_totalPages > 1 ? 1 : 0),
                          itemBuilder: (ctx, idx) {
                            if (idx == _models.length) {
                              return _buildPaginationBar();
                            }
                            final m = _models[idx];
                            return _buildModelItem(m);
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildPaginationBar() {
    if (_totalPages <= 1) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 20),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Previous Button
          ElevatedButton.icon(
            onPressed: (_hasPrevious && !_isLoadingModels && _selectedBrand != null)
                ? () => _loadModels(_selectedBrand!, page: _currentPage - 1)
                : null,
            icon: const Icon(Icons.arrow_back_ios_rounded, size: 12),
            label: const Text('Previous', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.lightGreen,
              foregroundColor: AppTheme.darkGreen,
              disabledBackgroundColor: Colors.grey.shade100,
              disabledForegroundColor: Colors.grey.shade400,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),

          // Page info
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Page $_currentPage of $_totalPages',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppTheme.textPrimary),
              ),
              Text(
                '$_totalCount Models Total',
                style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
              ),
            ],
          ),

          // Next Button
          ElevatedButton.icon(
            onPressed: (_hasNext && !_isLoadingModels && _selectedBrand != null)
                ? () => _loadModels(_selectedBrand!, page: _currentPage + 1)
                : null,
            icon: const Icon(Icons.arrow_forward_ios_rounded, size: 12),
            label: const Text('Next', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.grey.shade100,
              disabledForegroundColor: Colors.grey.shade400,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModelItem(PhoneModelItem model) {
    final imgBytes = ImageHelper.decodeBase64(model.imageBase64);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: GlassContainer(
        borderRadius: 18,
        padding: const EdgeInsets.all(12),
        child: ExpansionTile(
          shape: const Border(),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppTheme.border)),
            child: imgBytes != null ? ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.memory(imgBytes, fit: BoxFit.contain, gaplessPlayback: true)) : const Icon(Icons.phone_android, size: 24, color: AppTheme.primaryGreen),
          ),
          title: Text(
            model.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(
                '${model.variants.length} variants',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => ModelOverridesSheet.show(
                      context,
                      modelId: model.id,
                      modelName: model.name,
                      brandName: _selectedBrand?.name ?? '',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryGreen.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.35)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tune_rounded, size: 13, color: AppTheme.primaryGreen),
                          SizedBox(width: 4),
                          Text('Deductions', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showModelModal(model),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit, size: 13, color: AppTheme.textSecondary),
                          SizedBox(width: 4),
                          Text('Edit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _confirmDeleteModel(model),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.delete_outline, size: 13, color: Colors.redAccent),
                          SizedBox(width: 4),
                          Text('Delete', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.redAccent)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          children: [
            const Divider(),
            ...model.variants.map((v) {
                  final variantLabel = (v.ram != null && v.ram!.trim().isNotEmpty)
                      ? '${v.ram!.trim()} / ${v.storage}'
                      : v.storage;
                  return ListTile(
                    dense: true,
                    title: Text(variantLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    subtitle: Text('Mint: ₹${v.basePrice.toStringAsFixed(0)} · Min: ₹${v.minPrice.toStringAsFixed(0)}', style: const TextStyle(color: AppTheme.darkGreen, fontWeight: FontWeight.w700)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_note, color: AppTheme.primaryGreen, size: 22),
                          tooltip: 'Edit Price',
                          onPressed: () => _showVariantPriceModal(model, v),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19),
                          tooltip: 'Delete Variant',
                          onPressed: () => _confirmDeleteVariant(model, v),
                        ),
                      ],
                    ),
                  );
                }),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryGreen,
                    side: const BorderSide(color: AppTheme.primaryGreen),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Storage Variant', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  onPressed: () => _showAddVariantModal(model),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
