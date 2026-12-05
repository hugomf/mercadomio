import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import '../models/order.dart';
import '../services/order_service.dart';
import '../theme.dart';
import 'order_details_screen.dart';
import '../main.dart';

// Professional Order History Screen - Selling Point UI
class OrderHistoryScreen extends StatefulWidget {
  final OrderService orderService;
  /// Optional pre-loaded orders (used by the screenshot compare entry point
  /// when the backend auth flow is unavailable). When non-null, the screen
  /// renders this data instead of fetching.
  final OrderHistoryResponse? seedOrders;

  const OrderHistoryScreen({
    super.key,
    required this.orderService,
    this.seedOrders,
  });

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen>
    with TickerProviderStateMixin {
  late Future<OrderHistoryResponse> _ordersFuture;
  final ScrollController _scrollController = ScrollController();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

int _currentPage = 1;
  final int _limit = 10;
  final bool _isLoadingMore = false;
  final TextEditingController _searchController = TextEditingController();
  String _activeFilter = 'Todos';

  void _fetchOrders() {
    if (widget.seedOrders != null) return;
    setState(() {
      _ordersFuture = widget.orderService.getOrderHistory(
        page: _currentPage,
        limit: _limit,
        status: _activeFilter,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _ordersFuture = widget.seedOrders != null
        ? Future.value(widget.seedOrders)
        : widget.orderService.getOrderHistory(
            page: _currentPage,
            limit: _limit,
            status: _activeFilter,
          );
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    )..forward();
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeIn,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _animationController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial de Pedidos'),
      ),
      body: FutureBuilder<OrderHistoryResponse>(
          future: _ordersFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: CircularProgressIndicator(),
              );
            }

            if (snapshot.hasError) {
              return _buildErrorView(snapshot.error!);
            }

            if (!snapshot.hasData || snapshot.data!.orders.isEmpty) {
              return _buildEmptyView();
            }

            final orders = snapshot.data!.orders;

            if (MediaQuery.of(context).size.width >= 800) {
              return _buildDesktopLayout(orders);
            }

            return FadeTransition(
              opacity: _fadeAnimation,
              child: Column(
                children: [
                  _buildMobileFilters(),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        List<OrderResponse> displayed = orders;
                        if (widget.seedOrders != null) {
                          displayed = displayed.where((o) {
                            final matchesStatus = switch (_activeFilter) {
                              'En camino' =>
                                o.status != OrderStatus.completed &&
                                    o.status != OrderStatus.cancelled,
                              'Entregados' =>
                                o.status == OrderStatus.completed,
                              'Cancelados' =>
                                o.status == OrderStatus.cancelled,
                              _ => true,
                            };
                            return matchesStatus;
                          }).toList();
                        }
                        final query =
                            _searchController.text.trim().toLowerCase();
                        if (query.isNotEmpty) {
                          displayed = displayed
                              .where((o) =>
                                  o.id.toLowerCase().contains(query))
                              .toList();
                        }
                        if (displayed.isEmpty) {
                          if (_activeFilter != 'Todos' ||
                              query.isNotEmpty) {
                            return _buildFilteredEmptyView();
                          }
                          return _buildEmptyView();
                        }
                        return RefreshIndicator(
                          onRefresh: () async {
                            _currentPage = 1;
                            _fetchOrders();
                          },
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount:
                                displayed.length + (_isLoadingMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index >= displayed.length) {
                                return const Padding(
                                  padding:
                                      EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                      child: CircularProgressIndicator()),
                                );
                              }
                              final order = displayed[index];
                              return Padding(
                                padding:
                                    const EdgeInsets.only(bottom: 16),
                                child: OrderCard(
                                  order: order,
                                  onTap: () =>
                                      _navigateToOrderDetails(order),
                                  animationDelay: index * 100,
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          // Navigate to continue shopping or cart
          Navigator.of(context).pushNamed('/products');
        },
        child: const Icon(Icons.shopping_bag),
      ),
    );
  }

  Widget _buildErrorView(Object error) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 80,
            color: colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(
            'Error al cargar pedidos',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            error.toString(),
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () {
              _currentPage = 1;
              _fetchOrders();
            },
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyView() {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.shopping_cart_outlined,
            size: 80,
            color: colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            'Aún no tienes pedidos',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Tu historial de pedidos aparecerá aquí',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pushNamed('/products');
            },
            child: const Text('Empezar a comprar'),
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredEmptyView() {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 64, color: colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              'Sin pedidos en esta sección',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Prueba con otro filtro',
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                setState(() => _activeFilter = 'Todos');
                _currentPage = 1;
                _fetchOrders();
              },
              child: const Text('Ver todos'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileFilters() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search,
                  size: 20, color: colorScheme.outline),
              hintText: 'Buscar pedido...',
              isDense: true,
              filled: true,
              fillColor: colorScheme.surfaceContainerLowest,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.outlineVariant),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.primary, width: 2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter
                    in const ['Todos', 'En camino', 'Entregados', 'Cancelados'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(filter),
                      selected: _activeFilter == filter,
                      onSelected: (_) {
                        setState(() => _activeFilter = filter);
                        _currentPage = 1;
                        _fetchOrders();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(List<OrderResponse> orders) {
    final colorScheme = Theme.of(context).colorScheme;

    final filtered = orders.where((o) {
      final matchesStatus = switch (_activeFilter) {
        'En camino' =>
          o.status != OrderStatus.completed && o.status != OrderStatus.cancelled,
        'Entregados' => o.status == OrderStatus.completed,
        'Cancelados' => o.status == OrderStatus.cancelled,
        _ => true,
      };
      if (!matchesStatus) return false;
      final query = _searchController.text.trim().toLowerCase();
      if (query.isEmpty) return true;
      return o.id.toLowerCase().contains(query);
    }).toList();

    final activeOrder = orders
        .where((o) => o.status != OrderStatus.completed && o.status != OrderStatus.cancelled)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header: breadcrumb + title + search
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 16),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(
              bottom: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Breadcrumb: Inicio > Historial de Pedidos
                  Row(
                    children: [
                      InkWell(
                        onTap: _goToStorefront,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            'Inicio',
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: colorScheme.outline,
                      ),
                      Text(
                        'Historial de Pedidos',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Title + search — stacks at <700 (tablet narrow)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 700;
                      final title = Text(
                        'Historial de Pedidos',
                        style: TextStyle(
                          fontSize: isNarrow ? 28 : 32,
                          fontWeight: FontWeight.w900,
                          color: colorScheme.onSurface,
                        ),
                      );
                      final search = TextField(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: Icon(
                            Icons.search,
                            size: 20,
                            color: colorScheme.outline,
                          ),
                          hintText: 'Buscar pedido...',
                          isDense: true,
                          filled: true,
                          fillColor: colorScheme.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                BorderSide(color: colorScheme.outlineVariant),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                BorderSide(color: colorScheme.outlineVariant),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: colorScheme.primary,
                              width: 2,
                            ),
                          ),
                        ),
                      );
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            title,
                            const SizedBox(height: 12),
                            search,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: title),
                          const SizedBox(width: 16),
                          SizedBox(width: 280, child: search),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Filter tabs (underline style, matches Stitch)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final filter in const [
                            'Todos',
                            'En camino',
                            'Entregados',
                            'Cancelados',
                          ])
                            _buildDesktopFilterTab(filter),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    if (filtered.isEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  size: 64, color: colorScheme.outline),
                              const SizedBox(height: 12),
                              Text(
                                'Sin pedidos en esta sección',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      // Active order section
                      if (activeOrder.isNotEmpty) ...[
                        _buildDesktopSectionHeader(
                            'Pedido en curso', colorScheme),
                        const SizedBox(height: 16),
                        _buildDesktopActiveBanner(activeOrder.first),
                        const SizedBox(height: 32),
                      ],
                      // Previous orders section
                      _buildDesktopSectionHeader('Anteriores', colorScheme),
                      const SizedBox(height: 16),
                      for (final order in filtered)
                        _buildDesktopOrderCard(order),
                    ],

                    const SizedBox(height: 32),
                    // Support block
                    _buildDesktopSupportCard(colorScheme),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopFilterTab(String label) {
    final colorScheme = Theme.of(context).colorScheme;
    final selected = _activeFilter == label;
    return InkWell(
      onTap: () {
        setState(() => _activeFilter = label);
        _currentPage = 1;
        _fetchOrders();
      },
      child: Container(
        padding: const EdgeInsets.only(right: 28),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              color:
                  selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopSectionHeader(String title, ColorScheme colorScheme) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface,
      ),
    );
  }

  Widget _buildDesktopActiveBanner(OrderResponse order) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primaryContainer.withValues(alpha: 0.2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.local_shipping,
                color: colorScheme.onPrimaryContainer),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        order.status.displayName.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '#${order.id.substring(0, 4)}',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Llega hoy por la tarde',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${order.itemsCount} artículo${order.itemsCount != 1 ? 's' : ''} • \$${order.total.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          ElevatedButton(
            onPressed: () => _navigateToOrderDetails(order),
            style: ElevatedButton.styleFrom(
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            child: const Text('Rastrear pedido'),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopOrderCard(OrderResponse order) {
    final colorScheme = Theme.of(context).colorScheme;
    final cancelled = order.status == OrderStatus.cancelled;
    final completed = order.status == OrderStatus.completed;
    return Opacity(
      opacity: cancelled ? 0.75 : 1.0,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${order.id.substring(0, 8)}',
                            style: TextStyle(
                              fontSize: 14,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                          _buildDesktopInlineStatus(colorScheme, order.status),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        order.formattedDate,
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '\$${order.total.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${order.itemsCount} artículo${order.itemsCount != 1 ? 's' : ''}',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              height: 1,
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _navigateToOrderDetails(order),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.onSurface,
                      side: BorderSide(color: colorScheme.outline),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text('Ver detalles'),
                  ),
                ),
                if (completed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                'Pedido #${order.id.substring(0, 8)} añadido al carrito'),
                            backgroundColor: colorScheme.primary,
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        backgroundColor: colorScheme.surfaceContainerHigh,
                        foregroundColor: colorScheme.onSurface,
                        side: BorderSide.none,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.replay, size: 18),
                      label: const Text('Volver a pedir'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopInlineStatus(
      ColorScheme colorScheme, OrderStatus status) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(status.statusIcon, size: 14, color: status.statusAccentColor),
        const SizedBox(width: 4),
        Text(
          status.displayName,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: status.statusAccentColor,
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopSupportCard(ColorScheme colorScheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(Icons.help_center, size: 32, color: colorScheme.outline),
          const SizedBox(height: 8),
          Text(
            '¿No encuentras un pedido?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Podemos ayudarte a localizar información sobre pedidos pasados.',
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () {},
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Consultar soporte',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_forward,
                      size: 16, color: colorScheme.primary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _goToStorefront() {
    Get.offAll(() => const MainScreen());
  }

  void _navigateToOrderDetails(OrderResponse order) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => OrderDetailsScreen(
          order: order,
          orderService: widget.orderService,
        ),
      ),
    );
  }
}

// Professional Order Card Widget - Key selling point
class OrderCard extends StatefulWidget {
  final OrderResponse order;
  final VoidCallback onTap;
  final int animationDelay;

  const OrderCard({
    super.key,
    required this.order,
    required this.onTap,
    this.animationDelay = 0,
  });

  @override
  State<OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends State<OrderCard>
    with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.elasticOut,
    ));

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.elasticOut,
    ));

    // Delayed animation
    Future.delayed(Duration(milliseconds: widget.animationDelay), () {
      if (mounted) {
        _animationController.forward();
      }
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final order = widget.order;

    return SlideTransition(
      position: _slideAnimation,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: Card(
          elevation: 0,
          shadowColor: order.status.statusAccentColor.withValues(alpha: 0.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: widget.onTap,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: colorScheme.surfaceContainerLowest,
                boxShadow: AppTheme.softShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header with order ID and date
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pedido #${order.id.substring(0, 8)}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: order.status.statusBackgroundColor,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              order.status.statusIcon,
                              color: order.status.statusColor,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              order.status.displayName,
                              style: TextStyle(
                                color: order.status.statusColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Date and time
                  Text(
                    order.formattedDate,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Order items preview
                  if (order.items.length <= 3) ...[
                    // Show all items if 3 or fewer
                    for (var item in order.items) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildOrderItemRow(item),
                      ),
                    ],
                  ] else ...[
                    // Show first 2 items with "more" indicator
                    for (var i = 0; i < 2; i++) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildOrderItemRow(order.items[i]),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '+ ${order.items.length - 2} más',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // Total and action row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${order.itemsCount} producto${order.itemsCount != 1 ? 's' : ''}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '\$${order.total.toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                      // Progress indicator for active orders
                      if (order.status != OrderStatus.completed &&
                          order.status != OrderStatus.cancelled)
                        SizedBox(
                          width: 60,
                          height: 60,
                           child: CircularProgressIndicator(
                             value: order.progressPercentage,
                             backgroundColor: Colors.grey.shade200,
                             valueColor: AlwaysStoppedAnimation<Color>(
                               order.status.statusAccentColor,
                             ),
                            strokeWidth: 3,
                          ),
                        )
                      else
                        IconButton(
                          onPressed: widget.onTap,
                          icon: const Icon(Icons.chevron_right),
                          color: Theme.of(context).colorScheme.primary,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderItemRow(OrderItem item) {
    return Row(
      children: [
        // Product image placeholder
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: item.imageUrl != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    item.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.inventory_2),
                  ),
                )
              : const Icon(Icons.inventory_2, color: Colors.grey),
        ),
        const SizedBox(width: 12),
        // Product details
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName ?? 'Producto',
                style: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Cant: ${item.quantity} × \$${item.price.toStringAsFixed(2)}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        // Item total
        Text(
          '\$${item.total.toStringAsFixed(2)}',
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}
