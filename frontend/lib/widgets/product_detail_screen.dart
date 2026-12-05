import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/product.dart';
import '../services/product_service.dart';
import '../services/auth_service.dart';
import '../services/cart_controller.dart';

class ProductDetailScreen extends StatefulWidget {
  final String productId;

  const ProductDetailScreen({super.key, required this.productId});

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final ProductService productService = Get.find<ProductService>();
  final AuthService authService = Get.find<AuthService>();
  final CartController cartController = Get.find<CartController>();

  final Rx<Product?> _product = Rx<Product?>(null);
  final RxBool _isLoading = true.obs;
  final RxString _errorMessage = ''.obs;
  final RxInt _selectedImageIndex = 0.obs;
  final RxString _selectedVariantId = ''.obs;
  final RxInt _quantity = 1.obs;
  final RxList<Product> _relatedProducts = <Product>[].obs;
  final RxBool _relatedLoading = false.obs;
  final RxBool _showReviewForm = false.obs;
  final RxInt _reviewRating = 5.obs;
  final TextEditingController _reviewController = TextEditingController();
  final RxBool _isSubmittingReview = false.obs;

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  Product? get product => _product.value;
  bool get isLoading => _isLoading.value;
  String get errorMessage => _errorMessage.value;

  @override
  void initState() {
    super.initState();
    _loadProductDetails();
  }

  Future<void> _loadProductDetails() async {
    try {
      _isLoading.value = true;
      _errorMessage.value = '';

      final productDetails = await productService.getProductDetails(widget.productId);
      _product.value = productDetails;

      // Set default variant if available
      if (productDetails.variants.isNotEmpty) {
        _selectedVariantId.value = productDetails.variants.first.variantId;
      }

      _loadRelatedProducts();
    } catch (e) {
      _errorMessage.value = 'Error al cargar el producto: ${e.toString()}';
    } finally {
      _isLoading.value = false;
    }
  }

  Future<void> _loadRelatedProducts() async {
    try {
      _relatedLoading.value = true;
      final related = await productService.getRelatedProducts(widget.productId);
      _relatedProducts.value = related;
    } catch (_) {
      // Non-critical: leave the related products section empty on failure.
    } finally {
      _relatedLoading.value = false;
    }
  }

  double get _currentPrice {
    if (product == null) return 0.0;

    // If a variant is selected, use its price
    if (_selectedVariantId.value.isNotEmpty) {
      final selectedVariant = product!.variants.firstWhere(
        (v) => v.variantId == _selectedVariantId.value,
        orElse: () => product!.variants.first,
      );
      return selectedVariant.price > 0 ? selectedVariant.price : product!.basePrice;
    }

    return product!.basePrice;
  }

  void _addToCart() {
    if (product == null) return;

    cartController.addToCart(
      productId: product!.id,
      variantId: _selectedVariantId.value.isNotEmpty ? _selectedVariantId.value : null,
      quantity: _quantity.value,
    );

    Get.snackbar(
      'Agregado al carrito',
      '${product!.name} se agregó a tu carrito',
      duration: const Duration(milliseconds: 1500),
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      borderRadius: 8,
      backgroundColor: Get.theme.colorScheme.primary,
      colorText: Get.theme.colorScheme.onPrimary,
    );
  }

  Future<void> _toggleWishlist() async {
    if (product == null || !authService.isAuthenticated) {
      Get.snackbar(
        'Inicia sesión',
        'Inicia sesión para agregar artículos a tu lista de deseos',
        backgroundColor: Get.theme.colorScheme.tertiary,
        colorText: Get.theme.colorScheme.onTertiary,
        margin: const EdgeInsets.all(20),
        borderRadius: 8,
      );
      return;
    }

    try {
      // For now, just add to wishlist since we don't have isInWishlist method
      await authService.addToWishlist(product!.id);
      Get.snackbar(
        'Agregado a favoritos',
        '${product!.name} se agregó a tu lista de deseos',
        backgroundColor: Get.theme.colorScheme.tertiary,
        colorText: Get.theme.colorScheme.onTertiary,
        margin: const EdgeInsets.all(20),
        borderRadius: 8,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'No se pudo agregar a favoritos: ${e.toString()}',
        backgroundColor: Get.theme.colorScheme.error,
        colorText: Get.theme.colorScheme.onError,
        margin: const EdgeInsets.all(20),
        borderRadius: 8,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Obx(() {
        if (isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        if (errorMessage.isNotEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(errorMessage, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _loadProductDetails,
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          );
        }

        if (product == null) {
          return Center(
            child: Text(
              'Producto no encontrado',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          );
        }

        if (MediaQuery.of(context).size.width >= 800) {
          return _buildDesktopLayout();
        }

        // MOBILE layout: matches the Stitch mock with a sticky footer
        // containing the "Agregar al carrito" button.
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              // App Bar with Image Gallery + discount badge
              _buildMobileAppBarWithBadge(),

              // Product Information
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Product Title and Price
                      _buildProductHeader(),

                      const SizedBox(height: 16),

                      // Chips: "Pieza aprox. 120g" / "Origen: Local"
                      _buildMobileInfoChips(),

                      const SizedBox(height: 16),

                      // Image Gallery
                      _buildImageGallery(),

                      const SizedBox(height: 24),

                      // Variants
                      if (product!.variants.isNotEmpty) ...[
                        _buildVariantsSection(),
                        const SizedBox(height: 24),
                      ],

                      // Description
                      _buildDescriptionSection(),

                      const SizedBox(height: 24),

                      // Reviews Section
                      _buildReviewsSection(),

                      const SizedBox(height: 24),

                      // Related Products
                      _buildRelatedProductsSection(),

                      // Keep extra spacer so the sticky footer doesn't
                      // overlap the last content section.
                      const SizedBox(height: 96),
                    ],
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: _buildMobileStickyFooter(),
        );
      }),
    );
  }

  Widget _buildDesktopLayout() {
    final colorScheme = Theme.of(context).colorScheme;
    final discount = _desktopDiscount;
    return Column(
      children: [
        // Top bar with breadcrumb, search, nav, cart — matches Stitch TopNavBar
        Container(
          color: colorScheme.surface,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(
            children: [
              // Logo + search (left group)
              Expanded(
                flex: 2,
                child: Row(
                  children: [
                    Text(
                      'Mercadomio',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                        fontFamily: 'Inter',
                      ),
                    ),
                    const SizedBox(width: 24),
                    // Search field
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLowest,
                        border: Border.all(color: colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Icon(Icons.search,
                                size: 20, color: colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              decoration: InputDecoration(
                                hintText: 'Buscar productos...',
                                hintStyle: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 14,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Nav links (center)
              Expanded(
                flex: 2,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildDesktopNavLink('Produce', true, colorScheme),
                    _buildDesktopNavLink('Bakery', false, colorScheme),
                    _buildDesktopNavLink('Pantry', false, colorScheme),
                    _buildDesktopNavLink('Dairy', false, colorScheme),
                  ],
                ),
              ),
              // Actions: location, account, cart
              Expanded(
                flex: 1,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _buildDesktopIconButton(Icons.location_on_outlined,
                        'Ubicación', colorScheme),
                    _buildDesktopIconButton(Icons.person_outline, 'Cuenta',
                        colorScheme),
                    _buildDesktopIconButton(
                        Icons.shopping_cart_outlined, 'Carrito', colorScheme,
                        isPrimary: true),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Divider
        Container(
          height: 1,
          color: colorScheme.outlineVariant,
        ),
        // Main content
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Breadcrumb
                    _buildDesktopBreadcrumb(colorScheme),
                    const SizedBox(height: 24),
                    // Product Grid: 2 columns
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Image Gallery (5/12)
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  _buildDesktopMainImage(),
                                  if (discount != null)
                                    Positioned(
                                      top: 16,
                                      left: 16,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: colorScheme.primaryContainer,
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          '-${discount.round()}%',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color:
                                                colorScheme.onPrimaryContainer,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (product!.images.length > 1)
                                _buildDesktopThumbnails(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 32),
                        // Right: Info Panel (7/12)
                        Expanded(
                          flex: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Organic badge
                              if (_organicTag != null) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: colorScheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _organicTag!.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.8,
                                      color: colorScheme.onSecondaryContainer,
                                      fontFamily: 'Inter',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              // Product name
                              Text(
                                product!.name,
                                style: const TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.bold,
                                  height: 1.1,
                                  letterSpacing: -0.5,
                                  fontFamily: 'Inter',
                                ),
                              ),
                              const SizedBox(height: 12),
                              // Rating
                              Row(
                                children: [
                                  Row(
                                    children:
                                        buildRatingStars(product!.averageRating, 20),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${product!.averageRating.toStringAsFixed(1)} '
                                    '(${product!.reviewCount} reseñas)',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colorScheme.onSurfaceVariant,
                                      fontFamily: 'Inter',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              // Price row
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  if (discount != null) ...[
                                    Text(
                                      '\$${_desktopOriginalPrice.toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 18,
                                        decoration:
                                            TextDecoration.lineThrough,
                                        color: colorScheme.outline,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                  ],
                                  Text(
                                    '\$${_currentPrice.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 36,
                                      fontWeight: FontWeight.w800,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                  if (_unitLabel != null) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      '/ $_unitLabel',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 24),
                              // Quick Info Box
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildQuickInfoRow(Icons.eco, 'Origen',
                                        'Producción Local', colorScheme),
                                    const SizedBox(height: 12),
                                    _buildQuickInfoRow(Icons.local_shipping,
                                        'Entrega hoy',
                                        'Pide antes de las 2 PM', colorScheme),
                                    const SizedBox(height: 12),
                                    _buildQuickInfoRow(Icons.verified,
                                        'Calidad Premium',
                                        'Selección a mano', colorScheme),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 32),
                              if (product!.variants.isNotEmpty) ...[
                                _buildVariantsSection(),
                                const SizedBox(height: 20),
                              ],
                              // Purchase box with rounded-full stepper and button
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerLowest,
                                  border: Border.all(
                                      color: colorScheme.outlineVariant),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: colorScheme.onSurface
                                          .withValues(alpha: 0.05),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    _buildDesktopQuantityStepper(),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        onPressed: _addToCart,
                                        icon:
                                            const Icon(Icons.shopping_cart),
                                        label: const Text(
                                          'Agregar al carrito',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'Inter',
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 24, vertical: 16),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              _buildDesktopAccordions(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 48),
                    _buildReviewsSection(),
                    const SizedBox(height: 48),
                    _buildRelatedProductsSection(),
                  ],
                ),
              ),
            ),
          ),
        ),
        _buildDesktopFooter(colorScheme),
      ],
    );
  }

  Widget _buildDesktopFooter(ColorScheme colorScheme) {
    const links = [
      'About Us',
      'Contact',
      'Shipping Info',
      'Returns',
      'Privacy Policy',
      'Terms of Service',
    ];
    return Container(
      color: colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Text(
            'Mercadomio',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              fontFamily: 'Inter',
              color: colorScheme.secondary,
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 8,
            children: links
                .map((label) => InkWell(
                      onTap: () {},
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 20),
          Text(
            '© 2026 Mercadomio. Freshly picked Mexican flavors delivered to your door.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.secondary,
            ),
          ),
        ],
      ),
    );
  }

  /// Discount percent computed by the backend pricing engine (difference
  /// between base price and resolved price). Only present when a real
  /// discount applies. Null otherwise.
  double? get _desktopDiscount {
    final attrs = product?.customAttributes;
    final raw = attrs?['discountPercent'];
    if (raw is num && raw > 0) return raw.toDouble();
    return null;
  }

  /// Original (base) price before the engine discount, derived from the
  /// current price and discount percent. Falls back to the current price
  /// when no discount applies.
  double get _desktopOriginalPrice {
    final discount = _desktopDiscount;
    if (discount == null) return _currentPrice;
    return _currentPrice / (1 - discount / 100);
  }

  /// Organic badge text when the product is marked as organic, either via a
  /// boolean or string `organic` custom attribute, or an 'org'-matching tag.
  String? get _organicTag {
    final attrs = product?.customAttributes;
    final raw = attrs?['organic'];
    if (raw is bool && raw) return 'Orgánico';
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    for (final tag in product?.tags ?? const []) {
      if (tag.toLowerCase().contains('org')) return tag;
    }
    return null;
  }

  /// Unit label provided by the backend pricing engine (e.g. 'kg', 'L').
  String? get _unitLabel {
    final raw = product?.customAttributes?['unit'];
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  /// Static breadcrumb for the desktop top bar: Inicio > category > name.
  /// 'Inicio' pops back to the previous screen; the current product name is
  /// the last (bold) segment.
  Widget _buildDesktopBreadcrumb(ColorScheme colorScheme) {
    final category = product?.category;
    final name = product?.name ?? '';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => Navigator.of(context).maybePop(),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                'Inicio',
                style: TextStyle(
                  fontSize: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          if (category != null) ...[
            Icon(Icons.chevron_right,
                size: 16, color: colorScheme.outline),
            Text(
              category,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          Icon(Icons.chevron_right, size: 16, color: colorScheme.outline),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  // Helper for top nav links
  Widget _buildDesktopNavLink(String label, bool isActive, ColorScheme colorScheme) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: isActive
            ? Border(
                bottom: BorderSide(color: colorScheme.primary, width: 2),
              )
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
          color: isActive ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  // Helper for top bar icon buttons
  Widget _buildDesktopIconButton(IconData icon, String tooltip,
      ColorScheme colorScheme, {bool isPrimary = false}) {
    return Tooltip(
      message: tooltip,
      child: Container(
        margin: const EdgeInsets.only(left: 4),
        decoration: BoxDecoration(
          color: isPrimary ? colorScheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: IconButton(
          icon: Icon(icon, size: 22),
          color: isPrimary ? colorScheme.onPrimaryContainer : colorScheme.primary,
          onPressed: () {
            if (tooltip == 'Carrito') Get.toNamed('/cart');
            if (tooltip == 'Cuenta') Get.toNamed('/profile');
            if (tooltip == 'Ubicación') Get.snackbar('Ubicación', 'Seleccionar ubicación');
          },
        ),
      ),
    );
  }

  /// Renders 5 stars at the given size, supporting half-star ratings via
  /// Icons.star_half, matching the mock's Material Symbols star fill variation.
  List<Widget> buildRatingStars(double rating, double size) {
    return List.generate(5, (index) {
      final full = rating - index;
      IconData icon;
      if (full >= 0.75) {
        icon = Icons.star;
      } else if (full >= 0.25) {
        icon = Icons.star_half;
      } else {
        icon = Icons.star_border;
      }
      return Icon(icon, size: size, color: Colors.amber);
    });
  }

  Widget _buildQuickInfoRow(IconData icon, String label, String value,
      ColorScheme colorScheme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: '$label: ',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextSpan(text: value),
            ]),
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopQuantityStepper() {
    final colorScheme = Get.theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove),
            onPressed: () {
              if (_quantity.value > 1) {
                _quantity.value--;
              }
            },
          ),
          Obx(() => Container(
            width: 32,
            alignment: Alignment.center,
            child: Text(
              '${_quantity.value}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
          )),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () {
              _quantity.value++;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopAccordions() {
    // Borderless accordion joined by hairlines, matching the mock's
    // `border-t border-outline-variant divide-y divide-outline-variant` list.
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        children: [
          _buildAccordionItem(
            title: 'Descripción',
            initiallyExpanded: true,
            child: Text(
              product!.description,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          _buildAccordionItem(
            title: 'Información Nutrimental',
            child: Text(
              'Información nutrimental pendiente de agregar para este producto.',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          _buildAccordionItem(
            title: 'Consejos de Conservación',
            child: Text(
              'Guarda este producto en un lugar fresco y seco. Consume pronto para disfrutar su sabor al máximo.',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccordionItem({
    required String title,
    required Widget child,
    bool initiallyExpanded = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: ExpansionTile(
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontFamily: 'Inter',
          ),
        ),
        initiallyExpanded: initiallyExpanded,
        iconColor: colorScheme.onSurfaceVariant,
        collapsedIconColor: colorScheme.outline,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [child],
      ),
    );
  }

  Widget _buildDesktopMainImage() {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Obx(() {
            if (product!.images.isEmpty) {
              return CachedNetworkImage(
                imageUrl: product!.imageUrl,
                fit: BoxFit.contain,
                placeholder: (context, url) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  child: const Center(child: CircularProgressIndicator()),
                ),
                errorWidget: (context, url, error) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  child: Icon(Icons.image, size: 100, color: Theme.of(context).colorScheme.outline),
                ),
              );
            }
            final currentImage = product!.images[_selectedImageIndex.value];
            return CachedNetworkImage(
              imageUrl: currentImage.url,
              fit: BoxFit.contain,
              placeholder: (context, url) => Container(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: const Center(child: CircularProgressIndicator()),
              ),
              errorWidget: (context, url, error) => Container(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: Icon(Icons.image, size: 100, color: Theme.of(context).colorScheme.outline),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildDesktopThumbnails() {
    final colorScheme = Theme.of(context).colorScheme;
    final images = product!.images;
    final maxVisible = 4;
    final visible = images.take(maxVisible).toList();
    final overflow = images.length - visible.length;

    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1,
      children: List.generate(visible.length + (overflow > 0 ? 1 : 0), (index) {
        if (index >= visible.length) {
          // "+N" overflow tile, matches the mock's final less-prominent cell
          return Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            alignment: Alignment.center,
            child: Text(
              '+$overflow',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                fontFamily: 'Public Sans',
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final image = images[index];
        return Obx(() => GestureDetector(
          onTap: () => _selectedImageIndex.value = index,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: _selectedImageIndex.value == index
                    ? colorScheme.primary
                    : colorScheme.outlineVariant,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            clipBehavior: Clip.antiAlias,
            child: CachedNetworkImage(
              imageUrl: image.url,
              fit: BoxFit.cover,
              placeholder: (context, url) => Container(
                color: colorScheme.surfaceContainerHigh,
                child: const Center(child: CircularProgressIndicator()),
              ),
              errorWidget: (context, url, error) => Container(
                color: colorScheme.surfaceContainerHigh,
                child: Icon(Icons.image, color: colorScheme.outline),
              ),
            ),
          ),
        ));
      }),
    );
  }


  Widget _buildProductHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Product Name
        Text(
          product!.name,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 8),

        // Price
        Text(
          '\$${_currentPrice.toStringAsFixed(2)}',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),

        const SizedBox(height: 8),

        // Rating and Reviews
        Row(
          children: [
            Row(
              children: List.generate(5, (index) {
                return Icon(
                  Icons.star,
                  size: 20,
                  color: index < product!.averageRating.floor()
                      ? Colors.amber
                      : Theme.of(context).colorScheme.outlineVariant,
                );
              }),
            ),
            const SizedBox(width: 8),
            Text(
              '${product!.averageRating.toStringAsFixed(1)} (${product!.reviewCount} reseñas)',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),

        const SizedBox(height: 8),

        // SKU
        Text(
          'SKU: ${product!.sku}',
          style: TextStyle(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildImageGallery() {
    if (product == null || product!.images.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Imágenes',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 80,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: product!.images.length,
            itemBuilder: (context, index) {
              final image = product!.images[index];
              return Obx(() => GestureDetector(
                onTap: () => _selectedImageIndex.value = index,
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _selectedImageIndex.value == index
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: CachedNetworkImage(
                    imageUrl: image.url,
                    fit: BoxFit.cover,
                    placeholder: (context, url) => Container(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    errorWidget: (context, url, error) => Container(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: Icon(Icons.image, color: Theme.of(context).colorScheme.outline),
                    ),
                  ),
                ),
              ));
            },
          ),
        ),
      ],
    );
  }

  Widget _buildVariantsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Opciones',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: product!.variants.map((variant) {
            return Obx(() => ChoiceChip(
              label: Text(variant.name),
              selected: _selectedVariantId.value == variant.variantId,
              onSelected: (selected) {
                if (selected) {
                  _selectedVariantId.value = variant.variantId;
                }
              },
              selectedColor: Theme.of(context).colorScheme.primary,
              backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            ));
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildDescriptionSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Descripción',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          product!.description,
          style: const TextStyle(
            fontSize: 16,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildReviewsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Reseñas',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            TextButton(
              onPressed: () {
                _showReviewForm.value = true;
              },
              child: const Text('Ver todas'),
            ),
            TextButton.icon(
              onPressed: () {
                _showReviewForm.value = true;
              },
              icon: const Icon(Icons.rate_review, size: 18),
              label: const Text('Escribir'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Review form
        Obx(() {
          if (!_showReviewForm.value) return const SizedBox.shrink();
          return _buildReviewForm();
        }),

        // Rating Breakdown
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          product!.averageRating.toStringAsFixed(1),
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Row(
                          children: List.generate(5, (index) {
                            return Icon(
                              Icons.star,
                              size: 20,
                              color: index < product!.averageRating.floor()
                                  ? Colors.amber
                                  : Theme.of(context).colorScheme.outlineVariant,
                            );
                          }),
                        ),
                        Text(
                          '${product!.reviewCount} reseñas',
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        _buildRatingBar(5, 0.8),
                        _buildRatingBar(4, 0.6),
                        _buildRatingBar(3, 0.3),
                        _buildRatingBar(2, 0.1),
                        _buildRatingBar(1, 0.05),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Recent Reviews
        if (product!.reviews.isNotEmpty) ...[
          ...product!.reviews.take(3).map((review) => _buildReviewItem(review)),
        ] else
          Text(
            'Aún no hay reseñas. ¡Sé el primero en opinar sobre este producto!',
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildRatingBar(int stars, double percentage) {
    return Row(
      children: [
        Text('$stars'),
        const SizedBox(width: 4),
        const Icon(Icons.star, size: 16, color: Colors.amber),
        const SizedBox(width: 8),
        Expanded(
          child: LinearProgressIndicator(
            value: percentage,
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.amber),
          ),
        ),
        const SizedBox(width: 8),
        Text('${(percentage * 100).toInt()}%'),
      ],
    );
  }

  Widget _buildReviewItem(Review review) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Row(
                children: List.generate(5, (index) {
                  return Icon(
                    Icons.star,
                    size: 16,
                    color: index < review.rating ? Colors.amber : Theme.of(context).colorScheme.outlineVariant,
                  );
                }),
              ),
              const SizedBox(width: 8),
              Text(
                review.userName,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                '${review.createdAt.day}/${review.createdAt.month}/${review.createdAt.year}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(review.comment),
        ],
      ),
    );
  }

  Widget _buildReviewForm() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Escribir una reseña',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              IconButton(
                onPressed: () {
                  _showReviewForm.value = false;
                },
                icon: const Icon(Icons.close),
                tooltip: 'Cerrar',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Calificación',
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Obx(() {
            return Row(
              children: List.generate(5, (index) {
                return IconButton(
                  onPressed: () {
                    _reviewRating.value = index + 1;
                  },
                  icon: Icon(
                    index < _reviewRating.value ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                    size: 32,
                  ),
                );
              }),
            );
          }),
          const SizedBox(height: 12),
          TextField(
            controller: _reviewController,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Escribe tu opinión sobre este producto...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding: const EdgeInsets.all(12),
            ),
          ),
          const SizedBox(height: 12),
          Obx(() {
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () {
                    _showReviewForm.value = false;
                    _reviewController.clear();
                    _reviewRating.value = 5;
                  },
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isSubmittingReview.value
                      ? null
                      : () async {
                          if (_reviewController.text.trim().isEmpty) {
                            Get.snackbar(
                              'Escribe algo',
                              'Por favor escribe un comentario para tu reseña',
                              backgroundColor: colorScheme.tertiary,
                              colorText: colorScheme.onTertiary,
                              margin: const EdgeInsets.all(20),
                              borderRadius: 8,
                            );
                            return;
                          }

                          if (!authService.isAuthenticated) {
                            Get.snackbar(
                              'Inicia sesión',
                              'Debes iniciar sesión para escribir una reseña',
                              backgroundColor: colorScheme.tertiary,
                              colorText: colorScheme.onTertiary,
                              margin: const EdgeInsets.all(20),
                              borderRadius: 8,
                            );
                            return;
                          }

                          _isSubmittingReview.value = true;
                          try {
                            final success = await productService.addProductReview(
                              widget.productId,
                              _reviewRating.value,
                              _reviewController.text.trim(),
                            );

                            if (success) {
                              Get.snackbar(
                                'Reseña enviada',
                                'Gracias por tu opinión',
                                backgroundColor: colorScheme.primary,
                                colorText: colorScheme.onPrimary,
                                margin: const EdgeInsets.all(20),
                                borderRadius: 8,
                              );
                              _showReviewForm.value = false;
                              _reviewController.clear();
                              _reviewRating.value = 5;
                              // Reload product to show new review
                              _loadProductDetails();
                            } else {
                              Get.snackbar(
                                'Error',
                                'No se pudo enviar la reseña',
                                backgroundColor: colorScheme.error,
                                colorText: colorScheme.onError,
                                margin: const EdgeInsets.all(20),
                                borderRadius: 8,
                              );
                            }
                          } finally {
                            _isSubmittingReview.value = false;
                          }
                        },
                  child: _isSubmittingReview.value
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Enviar'),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRelatedProductsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Productos Similares',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            TextButton(
              onPressed: () {
                // TODO: Navigate to full related products view
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Text('Ver más'),
                  Icon(Icons.arrow_forward, size: 14),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Obx(() {
          if (_relatedLoading.value) {
            return const SizedBox(
              height: 200,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (_relatedProducts.isEmpty) {
            return const SizedBox.shrink();
          }
          final isDesktop =
              MediaQuery.of(context).size.width >= 800;
          if (isDesktop) {
            return GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 0.8,
              children: _relatedProducts
                  .take(4)
                  .map((p) => _buildRelatedProductCard(p))
                  .toList(),
            );
          }
          return SizedBox(
            height: 240,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _relatedProducts.length,
              itemBuilder: (context, index) {
                return _buildRelatedProductCard(_relatedProducts[index],
                    compact: true);
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildRelatedProductCard(Product related, {bool compact = false}) {
    final colorScheme = Theme.of(context).colorScheme;
    final unitLabel = related.customAttributes?['unit']?.toString();
    return Container(
      width: compact ? 150 : null,
      margin: compact ? const EdgeInsets.only(right: 12) : null,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.03),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: CachedNetworkImage(
                    imageUrl: related.imageUrl,
                    fit: BoxFit.cover,
                    placeholder: (context, url) => Container(
                      color: colorScheme.surfaceContainerHigh,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    errorWidget: (context, url, error) => Container(
                      color: colorScheme.surfaceContainerHigh,
                      child: Icon(Icons.image,
                          color: colorScheme.outline),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: GestureDetector(
                    onTap: _toggleWishlist,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.8),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        authService.isAuthenticated
                            ? Icons.favorite
                            : Icons.favorite_border,
                        size: 18,
                        color: authService.isAuthenticated
                            ? colorScheme.error
                            : colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  related.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (unitLabel != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    unitLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '\$${related.basePrice.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () =>
                          cartController.addToCart(productId: related.id),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.add,
                          size: 16,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }


  /// Mobile App Bar with discount badge overlaid on the hero image.
  Widget _buildMobileAppBarWithBadge() {
    final colorScheme = Theme.of(context).colorScheme;
    return SliverAppBar(
      expandedHeight: 240,
      pinned: true,
      surfaceTintColor: Colors.transparent,
      backgroundColor: Colors.transparent,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).maybePop(),
        color: Colors.white,
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.share),
          onPressed: () => Get.snackbar(
            'Compartir',
            'Compartiendo ${product!.name}',
            backgroundColor: colorScheme.tertiary,
            colorText: colorScheme.onTertiary,
            margin: const EdgeInsets.all(20),
            borderRadius: 8,
          ),
          color: Colors.white,
        ),
        Obx(() => IconButton(
            icon: Icon(
              authService.isAuthenticated
                  ? Icons.favorite
                  : Icons.favorite_border,
              color: authService.isAuthenticated
                  ? colorScheme.tertiary
                  : Colors.white,
            ),
            onPressed: _toggleWishlist,
          )),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Obx(() {
          if (product == null || product!.images.isEmpty) {
            return CachedNetworkImage(
              imageUrl: product?.imageUrl ?? '',
              fit: BoxFit.cover,
              placeholder: (context, url) => Container(
                color: colorScheme.surfaceContainerHigh,
                child: const Center(child: CircularProgressIndicator()),
              ),
              errorWidget: (context, url, error) => Container(
                color: colorScheme.surfaceContainerHigh,
                child: const Icon(Icons.image, size: 80),
              ),
            );
          }
          final currentImage = product!.images[_selectedImageIndex.value];
          return CachedNetworkImage(
            imageUrl: currentImage.url,
            fit: BoxFit.cover,
            placeholder: (context, url) => Container(
              color: colorScheme.surfaceContainerHigh,
              child: const Center(child: CircularProgressIndicator()),
            ),
            errorWidget: (context, url, error) => Container(
              color: colorScheme.surfaceContainerHigh,
              child: const Icon(Icons.image, size: 80),
            ),
          );
        }),
      ),
    );
  }

  /// Info chips shown below the product title on mobile ("Pieza aprox." / "Origen").
  Widget _buildMobileInfoChips() {
    final colorScheme = Theme.of(context).colorScheme;
    final unitLabel = _unitLabel;
    final category = product?.category;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (unitLabel != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Pieza aprox. $unitLabel',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSecondaryContainer,
                fontFamily: 'Inter',
              ),
            ),
          ),
        if (category != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Origen: Local',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: colorScheme.onTertiaryContainer,
                fontFamily: 'Inter',
              ),
            ),
          ),
      ],
    );
  }

  /// Sticky footer on mobile with the quantity selector + "Agregar al Carrito"
  /// button (matches the Stitch mobile mock's persistent checkout bar).
  Widget _buildMobileStickyFooter() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant),
        ),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            _buildDesktopQuantityStepper(),
            const SizedBox(width: 16),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _addToCart,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.shopping_cart),
                label: const Text(
                  'Agregar al Carrito',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Inter',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
