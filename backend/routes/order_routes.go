package routes

import (
	"mercadomio-backend/handlers"
	"mercadomio-backend/middleware"
	"mercadomio-backend/services"

	"github.com/gofiber/fiber/v2"
)

// SetupOrderRoutes configures all order-related routes
func SetupOrderRoutes(app *fiber.App, orderHandlers *handlers.OrderHandlers, oidc *services.OidcService) {
	// Admin routes (must be registered before /api/orders/:id to avoid conflicts)
	admin := app.Group("/api/orders/admin", middleware.AdminMiddleware(oidc))
	admin.Get("/", orderHandlers.GetOrdersAdmin)
	admin.Get("/stats", orderHandlers.GetOrderStats)

	// Order API routes — all require authentication (userID from JWT)
	orders := app.Group("/api/orders", middleware.AuthMiddleware(oidc))
	orders.Get("/", orderHandlers.GetUserOrders)                // Get user orders
	orders.Post("/", orderHandlers.CreateOrder)                 // Create new order
	orders.Get("/:id", orderHandlers.GetOrder)                 // Get specific order
	orders.Put("/:id/status", orderHandlers.UpdateOrderStatus) // Update order status
	orders.Post("/:id/payment", orderHandlers.AddPaymentInfo)  // Add payment info
}
