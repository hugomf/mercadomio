import 'package:material_ui/material_ui.dart';
import '../models/order.dart';
import '../services/order_service.dart';
import '../theme.dart';

// Premium Order Details Screen - Complete order tracking experience
class OrderDetailsScreen extends StatefulWidget {
  final OrderResponse order;
  final OrderService orderService;

  const OrderDetailsScreen({
    super.key,
    required this.order,
    required this.orderService,
  });

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen>
    with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _simulateOrderAction(OrderStatus newStatus) async {
    setState(() => _isLoading = true);

    try {
      // Simulate order update - in real app this would call the API
      await widget.orderService.updateOrderStatus(
        widget.order.id,
        newStatus,
      );

      // For demo purposes, create an updated version of the order
      // In real app, this would come from the service response
      setState(() {
        // Create a new order object with updated status
        // Note: Since OrderResponse is immutable, we'd need service to provide fresh data
        _isLoading = false;
      });

      // Refresh by navigating back and letting parent refresh
      // In real app, would emit event or use state management

      // Show success message
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Pedido actualizado a ${newStatus.displayName}'),
          backgroundColor: newStatus.statusAccentColor,
        ),
      );
    } catch (e) {
      setState(() => _isLoading = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo actualizar el pedido: ${e.toString()}'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;

    return Scaffold(
      appBar: AppBar(
        title: Text('Pedido #${order.id.substring(0, 8)}'),
        actions: [
          if (order.canBeCancelled && !_isLoading)
            IconButton(
              icon: const Icon(Icons.cancel),
              tooltip: 'Cancelar pedido',
              onPressed: () => _showCancelDialog(),
            ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Status Card
                _buildStatusCard(order),
                const SizedBox(height: 24),

                // Order Items
                _buildOrderItems(order),
                const SizedBox(height: 24),

                // Order Timeline
                if (order.statusTimeline.isNotEmpty) ...[
                  _buildOrderTimeline(order),
                  const SizedBox(height: 24),
                ],

                // Order Summary
                _buildOrderSummary(order),
                const SizedBox(height: 24),

                // Action Buttons
                _buildActionButtons(order),
              ],
            ),
          ),
        ),
    );
  }

  Widget _buildStatusCard(OrderResponse order) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTheme.outlineVariant),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: order.status.statusBackgroundColor,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  order.status.statusIcon,
                  color: order.status.statusColor,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Estado: ${order.status.displayName}',
                        style: TextStyle(
                          color: order.status.statusColor,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.formattedDate,
                        style: TextStyle(
                          color: order.status.statusColor,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Progress indicator for active orders
            if (order.status != OrderStatus.completed &&
                order.status != OrderStatus.cancelled)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: order.status.statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Progreso del pedido',
                          style: TextStyle(
                              color: order.status.statusColor,
                              fontWeight: FontWeight.w500),
                        ),
                        Text(
                          '${(order.progressPercentage * 100).round()}%',
                          style: TextStyle(
                              color: order.status.statusColor,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: order.progressPercentage,
                        backgroundColor:
                            order.status.statusColor.withValues(alpha: 0.2),
                        valueColor: AlwaysStoppedAnimation<Color>(
                            order.status.statusColor),
                        minHeight: 8,
                      ),
                    ),
                    if (order.estimatedDelivery.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Entrega estimada: ${order.estimatedDelivery}',
                        style: TextStyle(
                          color: order.status.statusColor,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderItems(OrderResponse order) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Productos',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            ...order.items.map((item) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _buildOrderItemRow(item),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderItemRow(OrderItem item) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Product image
          Container(
            width: 60,
            height: 60,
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
                : Icon(Icons.inventory_2, color: Theme.of(context).colorScheme.outline, size: 30),
          ),
          const SizedBox(width: 16),
          // Product details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName ?? 'Producto',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.quantity} × \$${item.price.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          // Item total
          Text(
            '\$${item.total.toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderTimeline(OrderResponse order) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Estado del Pedido',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            ...order.statusTimeline.map((timeline) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(right: 12),
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: timeline.isCompleted
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          timeline.description,
                          style: const TextStyle(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          timeline.formattedTime,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderSummary(OrderResponse order) {
    const summaryItems = [
      {'label': 'Subtotal', 'value': 0.0},
      {'label': 'Envío', 'value': 0.0},
      {'label': 'Impuestos', 'value': 0.0},
    ];

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Resumen del Pedido',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            ...summaryItems.map((item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    item['label'] as String,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    item['value'] == 0.0 ? 'Por calcularse' : '\$${(item['value'] as double).toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            )),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '\$${order.total.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(OrderResponse order) {
    return Column(
      children: [
        if (order.trackingNumber != null && order.trackingNumber!.isNotEmpty)
          ElevatedButton.icon(
            onPressed: () {
              // Would integrate with tracking service
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('La integración de rastreo estará disponible pronto'), backgroundColor: Theme.of(context).colorScheme.tertiary),
              );
            },
            icon: const Icon(Icons.track_changes),
            label: const Text('Rastrear paquete'),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        if (order.canBeReturned)
          OutlinedButton.icon(
            onPressed: () => _showReturnDialog(),
            icon: const Icon(Icons.replay),
            label: const Text('Solicitar devolución'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              side: BorderSide(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        if (order.status == OrderStatus.completed && !_isLoading)
          ElevatedButton.icon(
            onPressed: () => _showReorderDialog(),
            icon: const Icon(Icons.reorder),
            label: const Text('Reordenar productos'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.tertiary,
              foregroundColor: Theme.of(context).colorScheme.onTertiary,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        // Demo: Add payment simulation for pending orders
        if (order.status == OrderStatus.pending && !_isLoading)
          ElevatedButton.icon(
            onPressed: () async {
              await _simulateOrderAction(OrderStatus.paid);
            },
            icon: const Icon(Icons.payment),
            label: const Text('Completar pago'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.tertiary,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
      ].expand((widget) => [widget, const SizedBox(height: 12)]).toList()..removeLast(),
    );
  }

  void _showCancelDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancelar pedido'),
        content: const Text(
          '¿Estás seguro de que quieres cancelar este pedido? '
          'Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Volver'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await _simulateOrderAction(OrderStatus.cancelled);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Cancelar pedido'),
          ),
        ],
      ),
    );
  }

  void _showReturnDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Solicitar devolución'),
        content: const Text(
          '¿Quieres solicitar una devolución para este pedido? '
          'Nuestro equipo de atención al cliente te contactará pronto.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Volver'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(), // Would integrate with return system
            child: const Text('Solicitar'),
          ),
        ],
      ),
    );
  }

  void _showReorderDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reordenar productos'),
        content: const Text(
          '¿Quieres agregar estos productos de vuelta a tu carrito?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(), // Would integrate with cart service
            child: const Text('Agregar al carrito'),
          ),
        ],
      ),
    );
  }
}
