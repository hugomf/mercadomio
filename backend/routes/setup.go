package routes

import (
	"log"
	"mercadomio-backend/handlers"
	"mercadomio-backend/middleware"
	"mercadomio-backend/services"
	"os"

	"github.com/gofiber/fiber/v2"
	"github.com/gofiber/fiber/v2/middleware/logger"
)

// SetupRoutes configures all application routes
func SetupRoutes(app *fiber.App, deps *RouteDependencies) {
	// Setup middleware
	app.Use(logger.New())
	app.Use(middleware.SetupCORS())

	// Serve static images with CORS support
	imagesPath := os.Getenv("IMAGES_PATH")
	if imagesPath == "" {
		imagesPath = "./frontend/web/assets/images"
	}
	log.Printf("Setting up static file serving: /assets/images -> %s", imagesPath)

	// Configure static file serving for images
	app.Static("/assets/images", imagesPath, fiber.Static{
		Compress:      true,
		ByteRange:     true,
		Browse:        false,
		CacheDuration: 24 * 60 * 60 * 1000, // 24 hours
		MaxAge:        3600,                // 1 hour
	})

	// Initialize handlers
	productHandlers := handlers.NewProductHandlers(deps.ProductService, deps.SearchService, deps.AnalyticsService, deps.PricingService, deps.EventBus)
	cartHandlers := handlers.NewCartHandlers(deps.CartService)
	analyticsHandlers := handlers.NewAnalyticsHandlers(deps.AnalyticsService)

	// Initialize imgvault handlers
	imgVaultURL := os.Getenv("IMGVAULT_URL")
	if imgVaultURL == "" {
		imgVaultURL = "http://localhost:8081"
	}
	// Prefer a client_credentials token (machine identity) over a shared key.
	var imgVaultTokens handlers.TokenProvider
	if tokenURL := os.Getenv("USERBREW_TOKEN_URL"); tokenURL != "" {
		imgVaultTokens = services.NewClientCredentialsTokenProvider(
			tokenURL,
			os.Getenv("IMGVAULT_CLIENT_ID"),
			os.Getenv("IMGVAULT_CLIENT_SECRET"),
			os.Getenv("IMGVAULT_SCOPE"),
		)
	}
	imgVaultHandlers := handlers.NewImgVaultHandlers(imgVaultURL, os.Getenv("IMGVAULT_API_KEY"), imgVaultTokens)

	// Initialize Directus handlers
	directusURL := os.Getenv("DIRECTUS_URL")
	if directusURL == "" {
		directusURL = "http://localhost:8055"
	}
	directusHandlers := handlers.NewDirectusHandlers(directusURL)

	imageHandlers := handlers.NewImageHandlers()
	categoryHandlers := handlers.NewCategoryHandlers(deps.CategoryService)
	authHandlers := handlers.NewAuthHandlers(deps.AuthService)
	orderHandlers := handlers.NewOrderHandlers(deps.OrderService, deps.CartService, deps.ProductService)
	paymentHandlers := handlers.NewPaymentHandlers(deps.PaymentService)
	paymentRoutes := NewPaymentHandlers(paymentHandlers)
	pricingHandlers := handlers.NewPricingHandlers(deps.PricingService)

	// Setup routes
	SetupProductRoutes(app, productHandlers)
	SetupCartRoutes(app, cartHandlers, deps.OidcService)
	SetupAnalyticsRoutes(app, analyticsHandlers)
	SetupImageRoutes(app, imageHandlers, imgVaultHandlers, directusHandlers, deps.OidcService)
	SetupCategoryRoutes(app, categoryHandlers)
	SetupAuthRoutes(app, authHandlers, deps.OidcService)
	SetupOrderRoutes(app, orderHandlers, deps.OidcService)
	SetupPaymentRoutes(app, paymentRoutes)
	SetupPricingRoutes(app, pricingHandlers)

	// Health check endpoint
	app.Get("/health", func(c *fiber.Ctx) error {
		return c.JSON(fiber.Map{
			"status":  "ok",
			"service": "mercadomio-backend",
		})
	})
}

// RouteDependencies holds all the services needed for routes
type RouteDependencies struct {
	ProductService   services.ProductService
	SearchService    services.SearchService
	CartService      services.CartService
	AnalyticsService services.AnalyticsService
	CategoryService  services.CategoryService
	AuthService      *services.AuthService
	OidcService      *services.OidcService
	OrderService     *services.OrderService
	PaymentService   *services.PaymentService
	PricingService   *services.PricingService
	EventBus         services.EventBus
}
